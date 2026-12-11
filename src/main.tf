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
  for_each = aws_subnet.main_public_subnet

  subnet_id      = each.value.id
  route_table_id = aws_route_table.main_public_rt.id
}

resource "aws_eip" "nat_eip" {
  for_each = aws_subnet.main_public_subnet

  domain = "vpc"

  tags = { Name = "${var.project_name}-nat-eip-${each.key}" }
}

resource "aws_nat_gateway" "nat_gateway" {
  for_each = aws_subnet.main_public_subnet

  allocation_id     = aws_eip.nat_eip[each.key].id
  subnet_id         = each.value.id
  connectivity_type = "public"

  depends_on = [aws_internet_gateway.main_igw]

  tags = {
    Name = "${var.project_name}-nat-gateway-${each.key}"
  }
}

resource "aws_route_table" "main_private_rt" {
  for_each = var.private_subnets_cidr

  vpc_id = aws_vpc.main_vpc.id

  tags = {
    Name = "${var.project_name}-main-private-rt-${each.key}"
  }
}

resource "aws_route" "private_nat_route" {
  for_each = var.private_subnets_cidr

  destination_cidr_block = "0.0.0.0/0"
  route_table_id         = aws_route_table.main_private_rt[each.key].id
  nat_gateway_id         = aws_nat_gateway.nat_gateway[each.key].id
}

resource "aws_route_table_association" "main_private_subnet_rt_assn" {
  for_each = aws_subnet.main_private_subnet

  subnet_id      = each.value.id
  route_table_id = aws_route_table.main_private_rt[each.key].id
}

resource "aws_security_group" "alb_sg" {
  name        = "${var.project_name}-alb-sg"
  vpc_id      = aws_vpc.main_vpc.id
  description = "Allow HTTP traffic from the internet."

  ingress {
    description = "Allow HTTP"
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

  tags = { Name = "${var.project_name}-alb-sg" }
}

resource "aws_security_group" "frontend_sg" {
  name        = "${var.project_name}-frontend-sg"
  vpc_id      = aws_vpc.main_vpc.id
  description = "Allow all outbound and Allow HTTP traffic."

  ingress {
    description     = "Allow HTTP traffic from ALB."
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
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

resource "aws_lb" "main_alb" {
  name                       = "${var.project_name}-alb"
  internal                   = false
  load_balancer_type         = "application"
  enable_deletion_protection = false

  security_groups = [aws_security_group.alb_sg.id]

  subnets = [for subnet in aws_subnet.main_public_subnet : subnet.id]

  tags = { Name = "${var.project_name}-alb" }
}

resource "aws_instance" "backend_server" {
  for_each = var.private_subnets_cidr

  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  associate_public_ip_address = false
  subnet_id                   = aws_subnet.main_private_subnet[each.key].id
  vpc_security_group_ids      = [aws_security_group.backend_sg.id]
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = { Name = "${var.project_name}-backend-server-${each.key}" }

  user_data = file("${path.module}/user_data/backend_user_data.sh.tftpl")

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
  for_each = var.public_subnets_cidr

  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  associate_public_ip_address = true
  subnet_id                   = aws_subnet.main_public_subnet[each.key].id
  vpc_security_group_ids      = [aws_security_group.frontend_sg.id]
  user_data_replace_on_change = true

  tags = { Name = "${var.project_name}-frontend-server-${each.key}" }

  user_data = templatefile(
    "${path.module}/user_data/frontend_user_data.sh.tftpl",
    {
      backend_private_ip = aws_instance.backend_server[each.key].private_ip
    }
  )

  root_block_device {
    volume_size           = 16
    volume_type           = "gp3"
    encrypted             = false
    delete_on_termination = true
  }
}

resource "aws_lb_target_group" "frontend_tg" {
  name     = "${var.project_name}-frontend-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main_vpc.id

  target_type = "instance"

  health_check {
    enabled             = true
    protocol            = "HTTP"
    path                = "/"
    port                = "traffic-port"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200-399"
  }

  tags = { Name = "${var.project_name}-frontend-tg" }
}

resource "aws_lb_target_group_attachment" "frontend_attachment" {
  for_each = aws_instance.frontend_server

  target_group_arn = aws_lb_target_group.frontend_tg.arn
  target_id        = each.value.id
  port             = 80
}

resource "aws_lb_listener" "http_listener" {
  load_balancer_arn = aws_lb.main_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.frontend_tg.arn
  }
}
