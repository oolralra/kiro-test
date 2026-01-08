terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "ap-northeast-2"
}

# Default VPC 데이터 소스
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Security Group for ALB
resource "aws_security_group" "alb_sg" {
  name_prefix = "board-alb-sg"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "board-alb-sg"
  }
}

# Security Group for EC2 instances
resource "aws_security_group" "ec2_sg" {
  name_prefix = "board-ec2-sg"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port       = 8000
    to_port         = 8000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "board-ec2-sg"
  }
}

# DynamoDB Tables
resource "aws_dynamodb_table" "posts" {
  name           = "posts"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "id"

  attribute {
    name = "id"
    type = "S"
  }

  tags = {
    Name = "posts-table"
  }
}

resource "aws_dynamodb_table" "comments" {
  name           = "comments"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "id"

  attribute {
    name = "id"
    type = "S"
  }

  tags = {
    Name = "comments-table"
  }
}

# IAM Role for EC2 instances
resource "aws_iam_role" "ec2_role" {
  name = "board-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "dynamodb_policy" {
  name = "board-dynamodb-policy"
  role = aws_iam_role.ec2_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:Scan",
          "dynamodb:Query"
        ]
        Resource = [
          aws_dynamodb_table.posts.arn,
          aws_dynamodb_table.comments.arn
        ]
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "board-ec2-profile"
  role = aws_iam_role.ec2_role.name
}
# Launch Template for Posts Service
resource "aws_launch_template" "posts_service" {
  name_prefix   = "posts-service-"
  image_id      = "ami-0c2acfcb2ac4d02a0"  # Amazon Linux 2023
  instance_type = "t3.small"
  
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]
  
  iam_instance_profile {
    name = aws_iam_instance_profile.ec2_profile.name
  }

  user_data = base64encode(templatefile("${path.module}/user_data_posts.sh", {
    posts_service_url = "http://localhost:8000"
  }))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "posts-service"
      Service = "posts"
    }
  }
}

# Launch Template for Comments Service
resource "aws_launch_template" "comments_service" {
  name_prefix   = "comments-service-"
  image_id      = "ami-0c2acfcb2ac4d02a0"  # Amazon Linux 2023
  instance_type = "t3.small"
  
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]
  
  iam_instance_profile {
    name = aws_iam_instance_profile.ec2_profile.name
  }

  user_data = base64encode(templatefile("${path.module}/user_data_comments.sh", {
    posts_service_url = "http://${aws_lb.main.dns_name}/posts"
  }))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "comments-service"
      Service = "comments"
    }
  }
}

# Auto Scaling Group for Posts Service
resource "aws_autoscaling_group" "posts_service" {
  name                = "posts-service-asg"
  vpc_zone_identifier = data.aws_subnets.public.ids
  target_group_arns   = [aws_lb_target_group.posts.arn]
  health_check_type   = "ELB"
  
  min_size         = 1
  max_size         = 3
  desired_capacity = 1

  launch_template {
    id      = aws_launch_template.posts_service.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "posts-service-asg"
    propagate_at_launch = false
  }
}

# Auto Scaling Group for Comments Service
resource "aws_autoscaling_group" "comments_service" {
  name                = "comments-service-asg"
  vpc_zone_identifier = data.aws_subnets.public.ids
  target_group_arns   = [aws_lb_target_group.comments.arn]
  health_check_type   = "ELB"
  
  min_size         = 1
  max_size         = 3
  desired_capacity = 1

  launch_template {
    id      = aws_launch_template.comments_service.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "comments-service-asg"
    propagate_at_launch = false
  }
}

# Application Load Balancer
resource "aws_lb" "main" {
  name               = "board-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = data.aws_subnets.public.ids

  enable_deletion_protection = false

  tags = {
    Name = "board-alb"
  }
}

# Target Group for Posts Service
resource "aws_lb_target_group" "posts" {
  name     = "posts-tg"
  port     = 8000
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id

  health_check {
    enabled             = true
    healthy_threshold   = 2
    interval            = 30
    matcher             = "200"
    path                = "/health"
    port                = "traffic-port"
    protocol            = "HTTP"
    timeout             = 5
    unhealthy_threshold = 2
  }

  tags = {
    Name = "posts-target-group"
  }
}

# Target Group for Comments Service
resource "aws_lb_target_group" "comments" {
  name     = "comments-tg"
  port     = 8000
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id

  health_check {
    enabled             = true
    healthy_threshold   = 2
    interval            = 30
    matcher             = "200"
    path                = "/health"
    port                = "traffic-port"
    protocol            = "HTTP"
    timeout             = 5
    unhealthy_threshold = 2
  }

  tags = {
    Name = "comments-target-group"
  }
}

# ALB Listener
resource "aws_lb_listener" "main" {
  load_balancer_arn = aws_lb.main.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Board API Gateway"
      status_code  = "200"
    }
  }
}

# ALB Listener Rules
resource "aws_lb_listener_rule" "posts" {
  listener_arn = aws_lb_listener.main.arn
  priority     = 100

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.posts.arn
  }

  condition {
    path_pattern {
      values = ["/posts*"]
    }
  }
}

resource "aws_lb_listener_rule" "comments" {
  listener_arn = aws_lb_listener.main.arn
  priority     = 200

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.comments.arn
  }

  condition {
    path_pattern {
      values = ["/comments*"]
    }
  }
}

# Outputs
output "alb_dns_name" {
  description = "DNS name of the load balancer"
  value       = aws_lb.main.dns_name
}

output "posts_service_url" {
  description = "Posts service URL"
  value       = "http://${aws_lb.main.dns_name}/posts"
}

output "comments_service_url" {
  description = "Comments service URL"
  value       = "http://${aws_lb.main.dns_name}/comments"
}