resource "outscale_vm" "mail" {
  image_id           = var.mail_omi_id
  vm_type            = var.mail_vm_type
  keypair_name_wo    = var.keypair_name
  subnet_id          = var.mail_subnet_id
  security_group_ids = [var.mail_security_group_id]

  block_device_mappings {
    device_name = "/dev/sda1"
    bsu {
      volume_size           = var.mail_root_volume_size
      volume_type           = "gp2"
      delete_on_vm_deletion = true
    }
  }

  # Provisioned by Ansible (mail-setup/), not cloud-init user-data.
  lifecycle {
    ignore_changes = [user_data]
  }

  tags {
    key   = "Name"
    value = "${var.service_name}-server"
  }
  tags {
    key   = "service.name"
    value = var.service_name
  }
  tags {
    key   = "environment"
    value = var.environment
  }
}

resource "outscale_public_ip" "mail_ip" {
  tags {
    key   = "Name"
    value = "${var.service_name}-ip"
  }
  tags {
    key   = "service.name"
    value = var.service_name
  }
  tags {
    key   = "environment"
    value = var.environment
  }
}

resource "outscale_public_ip_link" "mail_ip_link" {
  vm_id     = outscale_vm.mail.vm_id
  public_ip = outscale_public_ip.mail_ip.public_ip
}
