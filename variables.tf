variable "aws_region" {
  description = "AWS region in which to create all resources."
  type        = string
  default     = "us-west-1"
}

variable "availability_zone" {
  type    = string
  default = "us-west-1a"
}

variable "project_name" {
  description = "Prefix for AWS resource names and Name tags; use lowercase kebab-case."
  type        = string
  default     = "cloudnine"
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "IPv4 CIDR block for the public subnet."
  type        = string
  default     = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  description = "IPv4 CIDR block for the public subnet."
  type        = string
  default     = "10.0.3.0/24"
}

variable "ami_id" {
  description = "Ubuntu AMI ID available in the selected AWS region."
  type        = string
  default     = "ami-0c2a4aafc35b7f4e1"
}

variable "instance_type" {
  description = "EC2 instance type."
  type        = string
  default     = "t3.small"
}
