resource "aws_vpc" "main" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = "${var.environment}-devops-vpc" }
}
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.20.1.0/24"
  map_public_ip_on_launch = true
  tags                    = { Name = "${var.environment}-public-subnet" }
}
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.environment}-igw" }
}
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
}
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
resource "aws_security_group" "app" {
  name        = "${var.environment}-devops-app"
  description = "Only HTTP application port; restrict source for real AWS"
  vpc_id      = aws_vpc.main.id
  ingress {
    description = "Assessment HTTP access; tighten CIDR before real AWS use"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
resource "aws_iam_role" "ec2" {
  name = "${var.environment}-devops-ec2-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}
resource "aws_iam_role_policy" "logs" {
  name = "write-cloudwatch-logs"
  role = aws_iam_role.ec2.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:CreateLogGroup"]
      Resource = "*"
    }]
  })
}
resource "aws_iam_instance_profile" "app" {
  name = "${var.environment}-devops-profile"
  role = aws_iam_role.ec2.name
}
resource "aws_cloudwatch_log_group" "app" {
  name              = "/devops-assessment/${var.environment}"
  retention_in_days = 7
}
resource "aws_instance" "app" {
  ami                    = "ami-00000000000000000"
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.app.name
  user_data              = <<-EOF
    #!/bin/bash
    set -eux
    # LocalStack simulation bootstrap placeholder: real AMI/user-data execution is not guaranteed.
    echo "LocalStack EC2 simulation for ${var.environment}" > /var/tmp/devops-assessment.txt
  EOF
  tags                   = { Name = "${var.environment}-devops-app" }
}
output "instance_id" { value = aws_instance.app.id }
output "log_group" { value = aws_cloudwatch_log_group.app.name }
