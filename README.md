# Pandoc AWS Terraform – Document Conversion API

A Flask API that converts documents using Pandoc, deployed to AWS EC2 via Terraform and GitHub Actions with OIDC authentication. The app image is built, scanned with Trivy and published to GitHub Container Registry automatically. Converted documents are stored in S3, and infrastructure is monitored via CloudWatch.

**Status**: The infrastructure is not running permanently to avoid AWS costs. It was deployed and tested in March 2026; it can be recreated at any time with `terraform apply`.

## Supported Formats
- Input: Markdown, HTML, DOCX, TXT
- Output: HTML, DOCX, MD, TXT

## Project History
- Feb–Mar 2026: built with GitLab CI/CD (OIDC to AWS), deployed and tested on AWS
- Dec 2026: migrated to GitHub Actions, added TFLint and Checkov, fixed security findings; automated the image build with Trivy scanning and GHCR publishing

---

## Tech Stack

- **App:** Python, Flask, Gunicorn, boto3, Pandoc
- **Container:** Docker, GitHub Container Registry(GHCR)
- **IaC:** Terraform (AWS provider)
- **Cloud:** AWS (EC2, VPC, S3, IAM, DynamoDB, EIP, CloudWatch)
- **CI/CD:** GitHub Actions (previously GitLab CI/CD)
- **Security:** OIDC, IAM least privilege, IMDSv2, encryption at rest, Checkov, TFLint, Trivy, SHA-pinned actions, state locking, S3 public access blocked

---

## Future Improvements
- Switch state locking from DynamoDB to S3-native locking (`use_lockfile`)
- Upload Trivy results to the GitHub Security tab (SARIF)
- Move the API behind an ALB with HTTPS in a private subnet
- Restrict egress and add a VPC endpoint for S3
- Make Checkov blocking, with documented skips for accepted findings
- Run Gitleaks in CI on every push
- PDF support via WeasyPrint

## Architecture Overview

```
GitHub Actions
├── App image (PR / version tag): build → Trivy scan → push to GHCR
├── checks (every push / PR): fmt → validate → TFLint → Checkov
└── deploy (manual, OIDC): plan → apply / destroy
        │
        ▼

AWS Infrastructure (eu-north-1)
├── VPC + Public Subnet + Internet Gateway
├── Security Group (SSH restricted to my IP + port 5000)
├── EC2 t3.micro
│   ├── IMDSv2 required, encrypted root volume
│   ├── IAM Instance Profile (S3 + CloudWatch access)
│   └── Docker container: ghcr.io/maria-horvath/pandoc-api
│       └── Flask API (Gunicorn, port 5000)
├── Elastic IP (static public IP)
├── S3 Bucket (document storage)
│   ├── Public access blocked, versioning + lifecycle rules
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
- **Dockerized Flask app** – served by Gunicorn
- **Automated image pipeline** – the app image is built, scanned with Trivy and published to GHCR on every version tag
- **S3 document storage** – every conversion saves both source and output file to S3 in a timestamped folder
- **Full IaC** – all AWS infrastructure defined in Terraform, provider versions pinned with a lock file
- **GitHub Actions CI/CD pipeline** – automatic checks on every push and pull request, manual plan / apply / destroy as a safety gate
- **Keyless authentication (OIDC)** – no static AWS credentials stored in GitHub; only short-lived credentials via AWS IAM OIDC Identity Provider
- **Security scanning** – Checkov and TFLint for Terraform code, Trivy for the container image
- **Remote state** – Terraform state in S3 with DynamoDB locking
- **CloudWatch monitoring** – log collection, CPU alarm, EC2 health alarm

---

## Project Structure

```
pandoc-aws-terraform/
├── .github/workflows/
│   ├── app.yml                 # build → Trivy scan → publish image to GHCR
│   └── terraform.yml           # CI: checks + manual OIDC deploy
├── app/
│   ├── app.py                  # Flask API (Pandoc wrapper + S3 integration)
│   ├── Dockerfile
│   └── requirements.txt
└── terraform/
    ├── main.tf                 # VPC, EC2, S3, IAM, security groups, CloudWatch
    ├── variables.tf
    ├── outputs.tf              # EC2 IP, API URL, SSH command
    ├── backend.tf              # S3 remote state + DynamoDB lock
    ├── user_data.sh            # EC2 startup: Docker + container + CloudWatch agent
    ├── .terraform.lock.hcl     # pinned provider versions
    └── terraform.tfvars.example
```


## CI/CD Pipeline

### App image workflow (app.yml)
```
pull request (app/ changed)          git push origin vX.Y.Z
            │                                  │
            ▼                                  ▼
   build → Trivy scan                build → Trivy scan → push to GHCR
                                     ghcr.io/maria-horvath/pandoc-api:vX.Y.Z
```

- Trivy fails the build on fixable CRITICAL/HIGH vulnerabilities, a vulnerable image is never published.
- The image tag always matches the git tag.
- The Trivy action is pinned to a commit SHA (supply-chain protection).


### Terraform workflow (terraform.yml)
```
push to main / pull request                  manual trigger (workflow_dispatch)
            │                                 Actions → Terraform → Run workflow
            ▼                                              │
┌───────────────────────────────┐                          │
│ checks (automatic)            │                          │
│ terraform fmt -check          │                          │
│ terraform init -backend=false │                          │
│ terraform validate            │                          │
│ TFLint                        │                          │
│ Checkov (security scan)       │                          │
└───────────────┬───────────────┘                          │
                └──────────────────┬───────────────────────┘
                                   ▼  only if checks pass
                 ┌───────────────────────────────────┐
                 │ deploy (manual, environment: dev) │
                 │ OIDC login → temporary AWS creds  │
                 │ terraform init (S3 backend)       │
                 │ action = plan    → plan           │
                 │ action = apply   → plan → apply   │
                 │ action = destroy → destroy        │
                 └───────────────────────────────────┘
```

- **checks** run on every push and pull request and need no AWS access.
- **deploy** runs only on a manual trigger, after the checks have passed, and authenticates to AWS with OIDC – no stored keys.

The checks job needs no AWS access, so it runs on every change. The deploy job runs only on a manual trigger and uses the dev environment.

### OIDC Authentication Flow

1. GitHub issues a short-lived OIDC token for the workflow run
2. AWS IAM verifies the token against the GitHub OIDC Identity Provider and the role's trust policy
3. AWS returns temporary credentials for the IAM role (60-minute TTL)
4. Terraform uses these credentials – they expire automatically after the job
5. No AWS access keys are stored in GitHub.

---

## Security Scanning

### Secret Scanning - Gitleaks

Before the repository was migrated from GitLab and published on GitHub, the full git history (36 commits) was scanned locally with Gitleaks: **no leaks found**.

![Gitleaks scan result](docs/images/gitleaks-scan.png)

### Container image – Trivy

The first Trivy scan found 12 fixable HIGH vulnerabilities. Fixed by:

- upgrading gunicorn 21.2.0 → 23.0.0 (HTTP request smuggling) and Werkzeug 3.0.1 → 3.0.6
- patching Debian packages (OpenSSL, zstd) with apt-get upgrade during the build
- removing setuptools and wheel from the final image (not needed at runtime)

### Terraform – Checkov
Checkov runs on every pull request (currently in report-only mode). After the hardening work: 49 passed, 10 failed.

**Fixed findings**

| Check | Fix |
|-------|-----|
| CKV_AWS_79 | IMDSv2 required on EC2 (protects instance role credentials from SSRF) |
| CKV_AWS_8 | Encrypted EC2 root volume |
| CKV_AWS_135 | EBS-optimized instance |
| CKV2_AWS_12 | Default VPC security group denies all traffic |
| CKV_AWS_21 | S3 versioning enabled |
| CKV2_AWS_61, CKV_AWS_300 | S3 lifecycle rules incl. aborting incomplete uploads |

---

## API Endpoints

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET    | `/`      | API info    |
| GET    | `/health`| Health check|
| POST   |`/convert`| Convert document |
| GET    | `/files` | List all conversions stored in S3 |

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
- Versioning enabled – overwritten or deleted files can be restored
- Lifecycle rules – expire 90 days, old versions after 30 days, incomplete uploads after 7 days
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
| Terraform | 1.12 (CI), AWS provider 5.x |
| App image |ghcr.io/maria-horvath/pandoc-api|
| S3 state bucket | pandoc-aws-terraform-state-mariah |
| DynamoDB lock table | terraform-state-locks |

---

## Prerequisites

- Terraform >= 1.0 (CI uses 1.12)
- AWS account with IAM permissions
- Docker (only for running the app locally - the image is published to GHCR by CI)

---

## Run


### 1. Run the app locally (no AWS needed)

Build and run from source:

```bash
docker build -t pandoc-api:local ./app
docker run -d --name pandoc-api-test -p 5000:5000 pandoc-api:local
```

Or run the published image without building:

```bash
docker run -d --name pandoc-api-test -p 5000:5000 ghcr.io/maria-horvath/pandoc-api:v1.0.1
```

Test and clean up:

```bash
curl http://localhost:5000/health

echo "# Hello World" > test.md
curl -F "file=@test.md" -F "output_format=html" http://localhost:5000/convert -o output.html

docker rm -f pandoc-api-test
```

Locally the `/files` endpoint and S3 storage need AWS credentials; conversion itself works without them.
![Local run: health check and conversion](docs/images/local-run.png)

### 2. Bootstrap (one-time manual setup)

**Both deployment options below** use a remote state in S3 with DynamoDB locking.
Create these once before the first `terraform init`:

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

### 3. Deploy to AWS from your machine (manual)

Before the first pipeline run create the above mentioned in AWS manually.

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```

Edit `terraform.tfvars`:
```hcl
my_ip        = "1.2.3.4/32"    # your public IP: curl -4 ifconfig.me
docker_image = "ghcr.io/maria-horvath/pandoc-api:v1.0.1"
```

```bash
cd terraform
terraform init
terraform plan
terraform apply

# when finished – avoid costs
terraform destroy
```
Test the deployed API:
```bash
#Health check
curl http://<EC2_IP>:5000/health

#Convert a document
echo "# Hello World" > test.md
curl -F "file=@test.md" -F "output_format=html" http://<EC2_IP>:5000/convert -o output.html

# List conversions in S3
curl http://<EC2_IP>:5000/files
```

### 4. Deploy from GitHub Actions
One-time AWS manual setup as mentioned in point 2., then:

1. Add an IAM OIDC identity provider:
   https://token.actions.githubusercontent.com, audience sts.amazonaws.com.

2. Create an IAM role with trust policy only allows this repository's dev environment
   (`repo:maria-horvath/pandoc-aws-terraform:environment:dev`).
3. Attach the required permissions: EC2, VPC, S3, IAM, DynamoDB, CloudWatch Logs.

**Repository variables** (Settings → Secrets and variables → Actions → Variables)

Variable	Description

| Variable | Description |
|----------|-------------|
| `AWS_ROLE_ARN` | IAM role assumed via OIDC |
| `MY_IP` | Your public IP in CIDR form (`x.x.x.x/32`) |
| `DOCKER_IMAGE` | Image to run on EC2 (e.g. `ghcr.io/maria-horvath/pandoc-api:v1.0.1`) |
| `PUBLIC_KEY` | SSH public key |

Run: **Actions → Terraform → Run workflow → plan / apply / destroy**.
After `apply`, test the API the same way as described above.

### 5. Release a new app version
```bash
git tag -a v1.1.0 -m "Release v1.1.0"
git push origin v1.1.0
```
Then update `docker_image` (default in `variables.tf` or the `DOCKER_IMAGE` variable) to the new tag.

---

## Cost Management

This project is designed to stay within AWS Free Tier limits.

- One `t3.micro` instance, created only when needed and destroyed afterwards
- 7-day log retention and S3 lifecycle rules keep storage small

### Daily Checks
Check running instances:

```bash
aws ec2 describe-instances \
  --filters "Name=instance-state-name,Values=running" \
  --query "Reservations[].Instances[].InstanceId" --output text
```

Stop all running instances

```bash
aws ec2 stop-instances --instance-ids $(aws ec2 describe-instances --filters "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].InstanceId" --output text)
```

### Budget Alert
AWS Budget alert is $1/month to catch accidental overages.



---

## Author

Maria Horvath – [GitHub](https://github.com/maria-horvath), [GitLab](https://gitlab.com/Mariahw)


**************************************
