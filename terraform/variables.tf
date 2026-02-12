variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Project name for tagging"
  type        = string
  default     = "pandoc-aws"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Public subnet CIDR"
  type        = string
  default     = "10.0.1.0/24"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "my_ip" {
  description = "Your IP for SSH access (format: x.x.x.x/32)"
  type        = string
  # Értéket terraform.tfvars-ban add meg!
}

variable "docker_image" {
  description = "Pandoc API Docker image"
  type        = string
  default     = "registry.gitlab.com/mariahw/pandoc-aws-terraform/pandoc-api:0.0.1"
}

variable "gitlab_token_user" { type = string }
variable "gitlab_token_pass" { type = string }
