terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = ">= 2.0"
    }
  }
}

resource "local_file" "ansible_hosts" {
  content = templatefile("${path.module}/hosts.ini.tpl", {
    mail_public_ip               = var.mail_public_ip
    ansible_ssh_private_key_file = var.ansible_ssh_private_key_file
  })
  filename = "${path.module}/../../mail-setup/hosts.ini"
}

resource "local_file" "ansible_vars" {
  content = templatefile("${path.module}/vars.yaml.tpl", {
    mail_public_ip               = var.mail_public_ip
    mail_private_ip              = var.mail_private_ip
    mail_domain                  = var.mail_domain
    mail_fqdn                    = var.mail_fqdn
    admin_allowed_ip_ranges_json = jsonencode(var.admin_allowed_ip_ranges)
  })
  filename = "${path.module}/../../mail-setup/group_vars/all/infra_vars.yaml"
}
