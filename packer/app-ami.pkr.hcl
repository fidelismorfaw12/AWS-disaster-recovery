########################################################################################################################
# Packer template for building a pre-baked app AMI in both regions.
#
# Build commands:
#   packer init packer/app-ami.pkr.hcl
#   packer build packer/app-ami.pkr.hcl
#
# The AMI bakes in:
#   - Amazon Linux 2023
#   - Node.js 20.x
#   - App source code (from /app directory)
#   - CloudWatch agent
#   - Systemd service
#
# Pre-baking the AMI means compute can be launched in minutes during failover,
# rather than provisioning + bootstrap + install (~10 minutes).
########################################################################################################################

packer {
  required_plugins {
    amazon = {
      version = ">= 1.2.8"
      source  = "github.com/hashicorp/amazon"
    }
  }
}

variable "aws_region_primary" {
  type    = string
  default = "us-east-1"
}

variable "aws_region_dr" {
  type    = string
  default = "eu-west-1"
}

variable "app_version" {
  type    = string
  default = "1.0.0"
}

variable "ami_prefix" {
  type    = string
  default = "dr-demo-app"
}

# Build AMI in both regions (one source, copy to DR)
source "amazon-ebs" "app" {
  region        = var.aws_region_primary
  ami_regions   = [var.aws_region_dr]
  ami_name      = "${var.ami_prefix}-${var.app_version}-{{ timestamp }}"
  instance_type = "t3.medium"
  source_ami_filter {
    filters = {
      name                = "al2023-ami-2023.*-x86_64"
      root-device-type    = "ebs"
      virtualization-type = "hvm"
    }
    most_recent = true
    owners      = ["amazon"]
  }
  ssh_username = "ec2-user"

  tags = {
    Name    = "${var.ami_prefix}-${var.app_version}"
    Version = var.app_version
    Project = "aws-disaster-recovery"
  }
}

build {
  name = "app-ami-build"
  sources = [
    "source.amazon-ebs.app"
  ]

  provisioner "file" {
    source      = "app"
    destination = "/tmp/app"
  }

  provisioner "shell" {
    inline = [
      "sudo yum update -y",
      "sudo yum install -y nodejs npm amazon-cloudwatch-agent",
      "sudo mkdir -p /opt/app",
      "sudo cp -r /tmp/app/* /opt/app/",
      "cd /opt/app && sudo npm install --production",
      # Set up systemd service
      "sudo tee /etc/systemd/system/app.service > /dev/null <<'EOF'",
      "[Unit]",
      "Description=DR Demo App",
      "After=network.target",
      "",
      "[Service]",
      "Type=simple",
      "User=root",
      "WorkingDirectory=/opt/app",
      "Environment=APP_PORT=8080",
      "ExecStart=/usr/bin/node /opt/app/server.js",
      "Restart=always",
      "RestartSec=10",
      "",
      "[Install]",
      "WantedBy=multi-user.target",
      "EOF",
      "sudo systemctl daemon-reload",
      "sudo systemctl enable app",
      # Cleanup
      "sudo rm -rf /tmp/app"
    ]
  }
}
