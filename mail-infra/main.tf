locals {
  service_name = var.service_name != null ? var.service_name : "${var.team_name}.mail"
  keypair_name = var.keypair_name != null ? var.keypair_name : "${var.team_name}_mail_infra_keypair"
  mail_fqdn    = "${var.mail_hostname}.${var.mail_domain}"
}

module "network" {
  source = "./network"

  region       = var.region
  service_name = local.service_name
  environment  = var.environment
  net_cidr     = var.net_cidr
  subnet_cidr  = var.subnet_cidr
}

module "security" {
  source = "./security"

  admin_allowed_ip_ranges       = var.admin_allowed_ip_ranges
  mail_client_allowed_ip_ranges = var.mail_client_allowed_ip_ranges
  mail_net_id                   = module.network.mail_net_id
  service_name                  = local.service_name
  environment                   = var.environment
  keypair_name                  = local.keypair_name
  ansible_ssh_private_key_file  = var.ansible_ssh_private_key_file
}

module "compute" {
  source = "./compute"

  service_name           = local.service_name
  environment            = var.environment
  mail_omi_id            = var.mail_omi_id
  keypair_name           = module.security.keypair_name
  mail_subnet_id         = module.network.mail_subnet_id
  mail_security_group_id = module.security.mail_security_group_id
  mail_vm_type           = var.mail_vm_type
  mail_root_volume_size  = var.mail_root_volume_size
}

module "ansible_config" {
  source = "./ansible_config"

  mail_public_ip               = module.compute.mail_public_ip
  mail_private_ip              = module.compute.mail_private_ip
  mail_domain                  = var.mail_domain
  mail_fqdn                    = local.mail_fqdn
  admin_allowed_ip_ranges      = var.admin_allowed_ip_ranges
  ansible_ssh_private_key_file = var.ansible_ssh_private_key_file
}
