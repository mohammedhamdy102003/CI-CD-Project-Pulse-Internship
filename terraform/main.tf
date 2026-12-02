data "http" "my_ip" {
  url = "https://checkip.amazonaws.com"
}
locals {
  my_ip = "${chomp(data.http.my_ip.response_body)}/32"
}
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

resource "aws_security_group" "ci" {
  name        = "boutique-sg"
  description = "boutique ci"

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
  cidr_blocks = [local.my_ip]
  }

  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
   cidr_blocks = [local.my_ip]
  }

  ingress {
    from_port   = 9000
    to_port     = 9000
    protocol    = "tcp"
  cidr_blocks = [local.my_ip]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "ci" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  vpc_security_group_ids = [aws_security_group.ci.id]

  root_block_device {
    volume_size = 40
    volume_type = "gp3"
  }

  tags = {
    Name = "boutique-ci"
  }
}

resource "aws_eip" "ci" {
  instance = aws_instance.ci.id
  domain   = "vpc"
}