#!/bin/bash
set -e  # Hiba esetén álljon le

# Logging (debug célból)
exec > /var/log/user_data.log 2>&1
echo "Starting user_data script at $(date)"

# System update
apt-get update -y
apt-get upgrade -y

# Docker telepítés
apt-get install -y \
    docker.io \
    awscli \
    curl

# Docker service indítás
systemctl start docker
systemctl enable docker
# Ubuntu user hozzáadása docker grouphoz
usermod -aG docker ubuntu

# CloudWatch Agent telepítés
wget https://s3.amazonaws.com/amazoncloudwatch-agent/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb
dpkg -i amazon-cloudwatch-agent.deb

# CloudWatch agent konfig
cat > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json << 'EOF'
{
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/log/user_data.log",
            "log_group_name": "/pandoc-api/dev",
            "log_stream_name": "{instance_id}/user_data"
          }
        ]
      }
    }
  }
}
EOF

# CloudWatch agent indítás
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config \
  -m ec2 \
  -s \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

# Pandoc API konténer indítása
docker run -d \
  --name pandoc-api \
  --restart unless-stopped \
  -p 5000:5000 \
  -e S3_BUCKET=pandoc-aws-documents-dev \
  ${docker_image}

# Health check (várj míg elindul)
echo "Waiting for API to start..."
sleep 30

curl -f http://localhost:5000/health && \
  echo "API is healthy!" || \
  echo "API health check failed!"

echo "user_data script completed at $(date)"