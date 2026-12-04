# Provider konfiguráció
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  required_version = ">= 1.0"
}

provider "aws" {
  region = var.aws_region
}

# ─────────────────────────────────────
# NETWORKING
# ─────────────────────────────────────

# VPC - saját hálózat (nem default!)
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name        = "${var.project_name}-vpc"
    Environment = var.environment
  }
}

#default SG lezárása - szabályok nélkül minden forgalmat tilt, így véletlenül sem kerülhet bele nyitott erőforrás
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name        = "${var.project_name}-default-sg"
    Environment = var.environment
  }
}

# Public Subnet - EC2 itt lesz
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = "${var.aws_region}a"
  map_public_ip_on_launch = true

  tags = {
    Name        = "${var.project_name}-public-subnet"
    Environment = var.environment
  }
}

# Internet Gateway - internet hozzáférés
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name        = "${var.project_name}-igw"
    Environment = var.environment
  }
}

# Route Table - forgalom irányítás internet felé
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name        = "${var.project_name}-public-rt"
    Environment = var.environment
  }
}

# Route Table Association - subnet + route table összerendelés
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# ─────────────────────────────────────
# SECURITY
# ─────────────────────────────────────

# Security Group - tűzfal szabályok
resource "aws_security_group" "app" {
  name        = "${var.project_name}-app-sg"
  description = "Security group for Pandoc API server"
  vpc_id      = aws_vpc.main.id

  # SSH - csak a te IP-dről
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
    description = "SSH from my IP only"
  }

  # Flask API - bárhonnan elérhető
  ingress {
    from_port   = 5000
    to_port     = 5000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Pandoc API access"
  }

  # Kimenő forgalom - minden szabad
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }

  tags = {
    Name        = "${var.project_name}-app-sg"
    Environment = var.environment
  }
}

# ─────────────────────────────────────
# SSH KEY PAIR
# ─────────────────────────────────────

resource "aws_key_pair" "main" {
  key_name   = "${var.project_name}-key"
  public_key = var.public_key

  tags = {
    Name        = "${var.project_name}-key"
    Environment = var.environment
  }
}

# ─────────────────────────────────────
# COMPUTE
# ─────────────────────────────────────

# AMI - legfrissebb Ubuntu 22.04
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical (Ubuntu)

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# EC2 Instance - Pandoc API szerver
resource "aws_instance" "app" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.app.id]
  key_name               = aws_key_pair.main.key_name
  iam_instance_profile   = aws_iam_instance_profile.ec2_profile.name

  user_data = templatefile("${path.module}/user_data.sh", {
    docker_image = var.docker_image
  })
  # külön sávszélességet kap
  ebs_optimized = true

  # kötelező IMDSv2 - védi az instance IAM szerepkörének ideiglenes kulcsait (SSRF támadás ellen)
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }
  # EBS titkosítva tárolódik az AWS által kezelt kulccsal
  root_block_device {
    encrypted = true
  }

  tags = {
    Name        = "${var.project_name}-app-server"
    Environment = var.environment
    AutoStop    = "true"
  }
}

# Elastic IP - statikus public IP
resource "aws_eip" "app" {
  instance = aws_instance.app.id
  domain   = "vpc"

  tags = {
    Name        = "${var.project_name}-eip"
    Environment = var.environment
  }
}

# ─────────────────────────────────────
# STORAGE
# ─────────────────────────────────────

# S3 Bucket - dokumentumok tárolása
resource "aws_s3_bucket" "documents" {
  bucket = "${var.project_name}-documents-${var.environment}"

  tags = {
    Name        = "${var.project_name}-documents"
    Environment = var.environment
  }
}

# S3 bucket - publikus hozzáférés tiltva
resource "aws_s3_bucket_public_access_block" "documents" {
  bucket = aws_s3_bucket.documents.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Verziózás: véletlen felülírás vagy törlés esetén visszaállítható a fájl
resource "aws_s3_bucket_versioning" "documents" {
  bucket = aws_s3_bucket.documents.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Lifecycle: a konvertált dokumentumok 90 nap után, a régi verziók 30 nap után törlődnek (tárhely és ktg nem nő korlátlanul)
resource "aws_s3_bucket_lifecycle_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id

  rule {
    id     = "expire-old-documents"
    status = "Enabled"

    filter {}

    expiration {
      days = 90
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    # A félbeszakadt feltöltések darabjai 7 nap után törlődnek
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.documents]
}

# ─────────────────────────────────────
# IAM
# ─────────────────────────────────────

# IAM Role - EC2 hozzáférhet S3-hoz és CloudWatch-hoz
resource "aws_iam_role" "ec2_s3_access" {
  name = "${var.project_name}-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })
}

# IAM Policy - S3 read/write
resource "aws_iam_role_policy" "s3_access" {
  name = "${var.project_name}-s3-policy"
  role = aws_iam_role.ec2_s3_access.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject",
        "s3:ListBucket"
      ]
      Resource = [
        aws_s3_bucket.documents.arn,
        "${aws_s3_bucket.documents.arn}/*"
      ]
    }]
  })
}

# IAM Policy - CloudWatch Logs írás
resource "aws_iam_role_policy" "cloudwatch_access" {
  name = "${var.project_name}-cloudwatch-policy"
  role = aws_iam_role.ec2_s3_access.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogStreams"
      ]
      Resource = "arn:aws:logs:*:*:*"
    }]
  })
}

# IAM Instance Profile - EC2-höz csatolható
resource "aws_iam_instance_profile" "ec2_profile" {
  name = "${var.project_name}-ec2-profile"
  role = aws_iam_role.ec2_s3_access.name
}

# ─────────────────────────────────────
# MONITORING - CloudWatch
# ─────────────────────────────────────

# CloudWatch Log Group - Docker/app logok
resource "aws_cloudwatch_log_group" "app" {
  name              = "/pandoc-api/${var.environment}"
  retention_in_days = 7

  tags = {
    Name        = "${var.project_name}-logs"
    Environment = var.environment
  }
}

# CloudWatch Alarm - magas CPU
resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${var.project_name}-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 120
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "EC2 CPU usage above 80%"

  dimensions = {
    InstanceId = aws_instance.app.id
  }

  tags = {
    Environment = var.environment
  }
}

# CloudWatch Alarm - EC2 status check
resource "aws_cloudwatch_metric_alarm" "api_health" {
  alarm_name          = "${var.project_name}-api-health"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "StatusCheckFailed"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  alarm_description   = "EC2 instance status check failed"

  dimensions = {
    InstanceId = aws_instance.app.id
  }

  tags = {
    Environment = var.environment
  }
}