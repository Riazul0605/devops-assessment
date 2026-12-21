# Terraform + LocalStack

This configuration is a provider/API simulation, not real AWS. EC2 AMI boot, IAM enforcement, network routing, and CloudWatch agent log shipping are not equivalent to real AWS.

## Start LocalStack
From repository root:
`docker compose -f localstack-compose.yml up -d`

## Create the state bucket
`aws --endpoint-url=http://localhost:4566 --region us-east-1 s3 mb s3://devops-tf-state`

## Initialize local state first
`cd terraform && terraform init -backend=false && terraform validate && terraform plan`

For S3 backend experiments, copy backend.hcl.example to backend.hcl, then:
`terraform init -reconfigure -backend-config=backend.hcl`
Use Terraform >=1.10 for S3 native lockfile. Confirm the lock object is created in LocalStack. Do not treat this as proof of AWS production readiness.

For real AWS later: remove LocalStack endpoint overrides and test credentials, use AWS CLI/SSO credentials, replace AMI with a valid regional AMI, restrict ingress CIDRs, add routing/NAT as required, and implement a real CloudWatch Agent configuration.

## EC2 apply limitation

The sample `aws_instance` uses a deliberately invalid placeholder AMI ID. This lets the resource shape be reviewed and planned, but it is not a bootable image and an EC2 create/apply is not a guaranteed LocalStack demonstration. To attempt API-level EC2 creation, first register or use an AMI ID supported by your LocalStack version, pass that ID into the resource, and verify the LocalStack EC2 feature support. This still does not prove a real guest OS boot or production EC2 behavior.
