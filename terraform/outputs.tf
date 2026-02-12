output "ec2_public_ip" {
  description = "EC2 instance public IP"
  value       = aws_eip.app.public_ip
}

output "api_url" {
  description = "Pandoc API URL"
  value       = "http://${aws_eip.app.public_ip}:5000"
}

output "api_health_check" {
  description = "API health check URL"
  value       = "http://${aws_eip.app.public_ip}:5000/health"
}

output "ssh_command" {
  description = "SSH command to connect to EC2"
  value       = "ssh -i ~/.ssh/id_ed25519 ubuntu@${aws_eip.app.public_ip}"
}

output "s3_bucket_name" {
  description = "S3 bucket name for documents"
  value       = aws_s3_bucket.documents.bucket
}

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}
