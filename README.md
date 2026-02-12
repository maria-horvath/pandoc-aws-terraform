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

# Work on project (2-3 hours)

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

Extra védelem:

AWS Budget alert ($1)
Lambda auto-stop (este 22:00)
Daily CLI check