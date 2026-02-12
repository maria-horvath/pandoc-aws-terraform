terraform {
  backend "s3" {
    bucket         = "pandoc-aws-terraform-state-mariah"
    key            = "dev/terraform.tfstate"
    region         = "eu-north-1"
    dynamodb_table = "terraform-state-locks"
    encrypt        = true
  }
}
