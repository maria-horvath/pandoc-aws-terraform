# Pandoc AWS Terraform – Document Conversion API

A production-ready Flask API that converts documents using Pandoc, deployed to AWS EC2 via Terraform and GitLab CI/CD with OIDC authentication. Converted documents are stored in S3, and infrastructure is monitored via CloudWatch.

---

## Architecture Overview

```
GitLab CI/CD Pipeline
        │
        ▼
Terraform (validate → plan → apply)
        │
        ▼
AWS Infrastructure
├── VPC + Public Subnet + Internet Gateway
├── Security Group (SSH restricted to my IP + port 5000)
├── EC2 t3.micro (eu-north-1)
│   ├── IAM Instance Profile (S3 + CloudWatch access)
│   └── Docker container: pandoc-api
│       └── Flask API (Gunicorn, port 5000)
├── Elastic IP (static public IP)
├── S3 Bucket (document storage)
│   └── conversions/
│       └── 2026-03-23_14-30-25/
│           ├── input/   (source file)
│           └── output/  (converted file)
├── IAM Role + Policies (S3 read/write, CloudWatch Logs)
└── CloudWatch
    ├── Log Group (app + user_data logs, 7 day retention)
    ├── Alarm: CPU > 80%
    └── Alarm: EC2 status check failed

Terraform Remote State
├── S3 Bucket (state file)
└── DynamoDB Table (state locking)
```

---

## Features

- **Document conversion API** – Markdown, HTML, DOCX, TXT input/output via Pandoc
- **Dockerized Flask app** – runs with Gunicorn in production mode
- **S3 document storage** – every conversion saves both source and output file to S3 in a timestamped folder
- **Full IaC** – all AWS infrastructure defined in Terraform
- **GitLab CI/CD pipeline** – validate / plan / apply / destroy stages
- **OIDC authentication** – no static AWS credentials stored anywhere; short-lived 20-minute tokens via AWS IAM Identity Provider
- **Remote state** – Terraform state in S3 with DynamoDB locking
- **CloudWatch monitoring** – log collection, CPU alarm, EC2 health alarm
- **Manual apply/destroy** – safety gate before any infrastructure change

---

## Project Structure

```
pandoc-aws-terraform/
├── app/
│   ├── app.py                  # Flask API (Pandoc wrapper + S3 integration)
│   ├── Dockerfile              # Container definition
│   └── requirements.txt
├── terraform/
│   ├── main.tf                 # EC2, VPC, S3, IAM, Security Group, CloudWatch
│   ├── variables.tf            # Input variables
│   ├── outputs.tf              # EC2 IP, API URL, SSH command
│   ├── backend.tf              # S3 remote state + DynamoDB lock
│   ├── user_data.sh            # EC2 startup script (Docker + CloudWatch agent)
│   └── terraform.tfvars.example
└── .gitlab-ci.yml              # CI/CD pipeline
```

---

## CI/CD Pipeline

```
push to main
     │
     ▼
[validate] terraform fmt + validate
     │
     ▼
[plan] terraform plan → artifact saved
     │
     ▼
[apply] ◀ manual trigger – applies infrastructure
     │
     ▼
[destroy] ◀ manual trigger – tears down everything
```

### OIDC Authentication Flow

Instead of storing long-lived AWS credentials in GitLab:

1. GitLab runner receives a short-lived JWT token per pipeline run
2. AWS IAM verifies the token against the GitLab OIDC Identity Provider
3. AWS issues temporary credentials (20-minute TTL)
4. Terraform uses these credentials – they expire automatically after the job
5. No static AWS keys are stored anywhere

---

## API Endpoints

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/` | API info |
| GET | `/health` | Health check |
| POST | `/convert` | Convert document |
| GET | `/files` | List all conversions stored in S3 |

### Convert Example

```bash
curl -F "file=@input.md" \
     -F "output_format=html" \
     http://<EC2_IP>:5000/convert \
     -o output.html
```

**Supported input formats:** `md`, `markdown`, `html`, `docx`, `txt`
**Supported output formats:** `html`, `docx`, `md`, `txt`

### List Conversions Example

```bash
curl http://<EC2_IP>:5000/files
```

Response:
```json
{
  "bucket": "pandoc-aws-documents-dev",
  "conversions": [
    "2026-03-23_14-30-25",
    "2026-03-22_10-15-42"
  ]
}
```

---

## S3 Document Storage

Every `/convert` call automatically saves both files to S3:

```
conversions/
└── 2026-03-23_14-30-25/
    ├── input/
    │   └── document.md        ← original uploaded file
    └── output/
        └── document.html      ← converted result
```

- Timestamped folders make it easy to match source and output files
- S3 bucket has public access fully blocked
- EC2 accesses S3 via IAM Instance Profile – no credentials needed in the app

---

## Monitoring

### CloudWatch Log Group

Application and startup logs are streamed to CloudWatch:

- Log group: `/pandoc-api/dev`
- Retention: 7 days
- Streams: `user_data` startup log

### CloudWatch Alarms

| Alarm | Condition | Description |
|-------|-----------|-------------|
| `pandoc-aws-high-cpu` | CPU > 80% for 2 periods | EC2 under high load |
| `pandoc-aws-api-health` | StatusCheckFailed > 0 | EC2 instance unhealthy |

Alarms visible in: AWS Console → CloudWatch → Alarms

---

## Infrastructure

| Resource | Value |
|----------|-------|
| Cloud | AWS |
| Region | eu-north-1 |
| Instance type | t3.micro (Free Tier) |
| OS | Ubuntu 22.04 LTS |
| VPC CIDR | 10.0.0.0/16 |
| Subnet | 10.0.1.0/24 |
| S3 state bucket | pandoc-aws-terraform-state-mariah |
| DynamoDB lock table | terraform-state-locks |

---

## Prerequisites

- Terraform >= 1.0
- AWS account with IAM permissions
- GitLab account with Container Registry
- Docker (for local image build and push)

---

## Local Setup

### 1. Build and push Docker image

```bash
docker build -t registry.gitlab.com/mariahw/pandoc-aws-terraform/pandoc-api:latest .
docker login registry.gitlab.com
docker push registry.gitlab.com/mariahw/pandoc-aws-terraform/pandoc-api:latest
```

### 2. Configure variables

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
my_ip        = "1.2.3.4/32"    # your public IP: curl -4 ifconfig.me
docker_image = "registry.gitlab.com/mariahw/pandoc-aws-terraform/pandoc-api:latest"
```

### 3. Deploy

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

### 4. Test the API

```bash
# Health check
curl http://<EC2_IP>:5000/health

# Convert a document
echo "# Hello World" > test.md
curl -F "file=@test.md" -F "output_format=html" http://<EC2_IP>:5000/convert -o output.html

# List conversions in S3
curl http://<EC2_IP>:5000/files
```

---

## GitLab CI/CD Setup

### Required CI/CD Variables

| Variable | Description | Sensitive |
|----------|-------------|-----------|
| `MY_IP` | Your public IP (x.x.x.x/32) | No |
| `TF_VAR_public_key` | SSH public key | No |
| `AWS_ROLE_ARN` | IAM Role ARN for OIDC | No |
| `AWS_DEFAULT_REGION` | AWS region (eu-north-1) | No |

> No AWS access keys are stored – authentication uses OIDC with 20-minute temporary credentials.

### AWS Setup for OIDC

1. Create IAM Identity Provider: `https://gitlab.com` (OpenID Connect)
2. Create IAM Role with trust policy scoped to this repository only
3. Attach required policies: EC2, VPC, S3, IAM, DynamoDB, CloudWatch Logs

### Bootstrap (one-time manual setup)

Before the first pipeline run, create these manually in AWS:

```bash
# S3 state bucket
aws s3api create-bucket \
  --bucket pandoc-aws-terraform-state-mariah \
  --region eu-north-1 \
  --create-bucket-configuration LocationConstraint=eu-north-1

# DynamoDB lock table
aws dynamodb create-table \
  --table-name terraform-state-locks \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region eu-north-1
```

---

## Tech Stack

- **App:** Python, Flask, Gunicorn, boto3, Pandoc
- **Container:** Docker, GitLab Container Registry
- **IaC:** Terraform
- **Cloud:** AWS (EC2, S3, VPC, IAM, DynamoDB, EIP, CloudWatch)
- **CI/CD:** GitLab CI/CD
- **Security:** OIDC federated identity, IAM least privilege, state locking, S3 public access blocked

---

## Author

Maria Horvath – [GitLab](https://gitlab.com/Mariahw)


**************************************

# pandoc-aws-deployment
Pandoc Flask API code, built in local Docker image, pushed to Registry.


## Docker Image

Available at Gitlab Container Registry:
docker pull registry.gitlab.com/mariahw/pandoc-aws-terraform/pandoc-api:1.0


## Supported Formats
- Input: Markdown, HTML, RST, TXT
- Output: HTML, DOCX, MD

## Future Improvements
- PDF support via WeasyPrint (requires larger AWS instance)

## Local Testing (before pushed to Registry)
docker build -t pandoc-api:latest ./app
docker run -p 5000:5000 pandoc-api:latest
curl http://localhost:5000/health
  
 curl -X POST \
  -F "file=@test.md" \
  -F "output_format=html" \
  http://localhost:5000/convert \
  -o output.html

docker stop pandoc-api-test
docker rm pandoc-api-test

rm test.md output.pdf output.html





## Cost Management

This project is designed to stay within AWS Free Tier limits.

### Free Tier Usage
- **EC2 instances**: 750 hours/month total
- **2 instances** (Bastion + App): Use only when needed
- **RDS**: 750 hours/month db.t3.micro (separate limit)

### Development Workflow
bash
# Start infrastructure
terraform apply -var-file="dev.tfvars"

# Stop infrastructure
terraform destroy -var-file="dev.tfvars"


### Daily Checks
bash
# Check running instances
aws ec2 describe-instances --filters "Name=instance-state-name,Values=running"

# Stop all running instances
aws ec2 stop-instances --instance-ids $(aws ec2 describe-instances --filters "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].InstanceId" --output text)


### Budget Alert
Set up AWS Budget alert at $1/month to catch accidental overages.

Extra védelem:

AWS Budget alert ($1)
Lambda auto-stop (este 22:00)
Daily CLI check