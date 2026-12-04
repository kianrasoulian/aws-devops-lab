locals {
  wp_fqdn = "wp.${var.base_domain}"
}

# Latest official Ubuntu 24.04 AMI (owner: Canonical)
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

# Default network: simplest choice for a lab
data "aws_vpc" "default" {
  default = true
}

resource "aws_key_pair" "this" {
  key_name   = "lab-key"
  public_key = file(pathexpand(var.public_key_path))
}

# ---------------------------------------------------------------------------
# Security groups
# Rules are written inline only. Never mix inline rules with separate
# aws_security_group_rule resources on the same group.
# ---------------------------------------------------------------------------

# GitLab and tools servers
resource "aws_security_group" "servers" {
  name        = "lab-servers-sg"
  description = "GitLab and tools servers"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH from my IP only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "node_exporter between lab servers"
    from_port   = 9100
    to_port     = 9100
    protocol    = "tcp"
    self        = true
  }

  ingress {
    description = "cAdvisor between lab servers"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    self        = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# WordPress server
resource "aws_security_group" "wp" {
  name        = "wp-lab-sg"
  description = "WordPress lab"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH from my IP only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description     = "SSH from lab servers (CI deploy)"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.servers.id]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description     = "node_exporter from monitoring server"
    from_port       = 9100
    to_port         = 9100
    protocol        = "tcp"
    security_groups = [aws_security_group.servers.id]
  }

  ingress {
    description     = "cAdvisor from monitoring server"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.servers.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---------------------------------------------------------------------------
# WordPress server (kept outside for_each on purpose)
# ---------------------------------------------------------------------------
resource "aws_instance" "wp" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.wp_instance_type
  key_name               = aws_key_pair.this.key_name
  vpc_security_group_ids = [aws_security_group.wp.id]

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    domain     = local.wp_fqdn
    acme_email = var.acme_email
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required" # IMDSv2
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  tags = {
    Name = "wp-lab"
  }
}

data "aws_eip" "wp" {
  id = var.wp_eip_allocation_id
}

resource "aws_eip_association" "wp" {
  instance_id   = aws_instance.wp.id
  allocation_id = var.wp_eip_allocation_id
}

# ---------------------------------------------------------------------------
# GitLab and tools servers (for_each over var.servers)
# ---------------------------------------------------------------------------
data "aws_eip" "servers" {
  for_each = var.servers
  id       = each.value.eip_allocation_id
}

resource "aws_instance" "servers" {
  for_each = var.servers

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = each.value.instance_type
  key_name               = aws_key_pair.this.key_name
  vpc_security_group_ids = [aws_security_group.servers.id]

  user_data = templatefile("${path.module}/user_data_base.sh.tftpl", {
    hostname = each.key
    swap_gb  = each.value.swap_gb
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = each.value.volume_size
    volume_type = "gp3"
    encrypted   = true
  }

  tags = {
    Name = each.key
  }
}

resource "aws_eip_association" "servers" {
  for_each      = var.servers
  instance_id   = aws_instance.servers[each.key].id
  allocation_id = each.value.eip_allocation_id
}
