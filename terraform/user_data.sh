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

docker login registry.gitlab.com \
  -u DEPLOY_TOKEN_USERNAME \
  -p DEPLOY_TOKEN_PASSWORD

# Pandoc API konténer indítása
docker run -d \
  --name pandoc-api \
  --restart unless-stopped \
  -p 5000:5000 \
  ${docker_image}

# Health check (várj míg elindul)
echo "Waiting for API to start..."
sleep 30

curl -f http://localhost:5000/health && \
  echo "API is healthy!" || \
  echo "API health check failed!"

echo "user_data script completed at $(date)"