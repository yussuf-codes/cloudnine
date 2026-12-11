data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/26.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_vpc" "main_vpc" {
  cidr_block = var.vpc_cidr

  tags = { Name = "${var.project_name}-main-vpc" }
}

resource "aws_internet_gateway" "main_igw" {
  vpc_id = aws_vpc.main_vpc.id

  tags = { Name = "${var.project_name}-main-igw" }
}

resource "aws_subnet" "main_public_subnet" {
  for_each = var.public_subnets_cidr

  vpc_id                  = aws_vpc.main_vpc.id
  cidr_block              = each.value
  availability_zone       = each.key
  map_public_ip_on_launch = true

  tags = { Name = "${var.project_name}-main-public-subnet-${each.key}" }
}

resource "aws_subnet" "main_private_subnet" {
  for_each = var.private_subnets_cidr

  vpc_id            = aws_vpc.main_vpc.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = { Name = "${var.project_name}-main-private-subnet-${each.key}" }
}

resource "aws_route_table" "main_public_rt" {
  vpc_id = aws_vpc.main_vpc.id

  tags = { Name = "${var.project_name}-main-public-rt" }
}

resource "aws_route" "internet_route" {
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main_igw.id
  route_table_id         = aws_route_table.main_public_rt.id
}

resource "aws_route_table_association" "main_public_subnet_rt_assn" {
  subnet_id      = aws_subnet.main_public_subnet.id
  route_table_id = aws_route_table.main_public_rt.id
}

resource "aws_eip" "nat_eip" {
  domain = "vpc"

  tags = { Name = "${var.project_name}-nat-eip" }
}

resource "aws_nat_gateway" "nat_gateway" {
  allocation_id     = aws_eip.nat_eip.id
  subnet_id         = aws_subnet.main_public_subnet.id
  connectivity_type = "public"

  depends_on = [aws_internet_gateway.main_igw]

  tags = { Name = "${var.project_name}-nat-gateway" }
}

resource "aws_route_table" "main_private_rt" {
  vpc_id = aws_vpc.main_vpc.id

  tags = { Name = "${var.project_name}-main-private-rt" }
}

resource "aws_route" "private_nat_route" {
  destination_cidr_block = "0.0.0.0/0"
  route_table_id         = aws_route_table.main_private_rt.id
  nat_gateway_id         = aws_nat_gateway.nat_gateway.id
}

resource "aws_route_table_association" "main_private_subnet_rt_assn" {
  subnet_id      = aws_subnet.main_private_subnet.id
  route_table_id = aws_route_table.main_private_rt.id
}

resource "aws_security_group" "frontend_sg" {
  name        = "${var.project_name}-frontend-sg"
  vpc_id      = aws_vpc.main_vpc.id
  description = "Allow all outbound and Allow HTTP traffic."

  ingress {
    description = "HTTP access"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project_name}-frontend-sg" }
}

resource "aws_security_group" "backend_sg" {
  name        = "${var.project_name}-backend-sg"
  vpc_id      = aws_vpc.main_vpc.id
  description = "Allow application traffic only from the frontend."

  ingress {
    description     = "Allow application traffic from the frontend security group."
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.frontend_sg.id]
  }

  egress {
    description = "Allow outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project_name}-backend-sg" }
}

resource "aws_instance" "backend_server" {
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  associate_public_ip_address = false
  subnet_id                   = aws_subnet.main_private_subnet.id
  vpc_security_group_ids      = [aws_security_group.backend_sg.id]
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = { Name = "${var.project_name}-backend-server" }

  user_data = file("${path.module}/user_data/backend_user_data.sh")

  root_block_device {
    volume_size           = 16
    volume_type           = "gp3"
    encrypted             = false
    delete_on_termination = true
  }

  depends_on = [
    aws_route.private_nat_route,
    aws_route_table_association.main_private_subnet_rt_assn,
  ]
}

resource "aws_instance" "frontend_server" {
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  associate_public_ip_address = true
  subnet_id                   = aws_subnet.main_public_subnet.id
  vpc_security_group_ids      = [aws_security_group.frontend_sg.id]
  user_data_replace_on_change = true

  tags = { Name = "${var.project_name}-frontend-server" }

  user_data = templatefile(
    "${path.module}/user_data/frontend_user_data.sh.tftpl",
    {
      backend_private_ip = aws_instance.backend_server.private_ip
    }
  )

  root_block_device {
    volume_size           = 16
    volume_type           = "gp3"
    encrypted             = false
    delete_on_termination = true
  }
}
