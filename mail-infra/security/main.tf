data "tls_public_key" "mail_key" {
  private_key_openssh = file(pathexpand(var.ansible_ssh_private_key_file))
}

resource "outscale_keypair" "mail_keypair" {
  keypair_name = var.keypair_name
  public_key   = data.tls_public_key.mail_key.public_key_openssh

  tags {
    key   = "service.name"
    value = var.service_name
  }
  tags {
    key   = "environment"
    value = var.environment
  }
}

resource "outscale_security_group" "mail" {
  description         = "Mail Server Security Group"
  security_group_name = "${var.service_name}-mail-sg"
  net_id              = var.mail_net_id

  tags {
    key   = "Name"
    value = "${var.service_name}-mail-sg"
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

resource "outscale_security_group_rule" "mail_ssh" {
  for_each          = toset(var.admin_allowed_ip_ranges)
  flow              = "Inbound"
  security_group_id = outscale_security_group.mail.security_group_id
  from_port_range   = 22
  to_port_range     = 22
  ip_protocol       = "tcp"
  ip_range          = each.value
}

resource "outscale_security_group_rule" "mail_smtp" {
  flow              = "Inbound"
  security_group_id = outscale_security_group.mail.security_group_id
  from_port_range   = 25
  to_port_range     = 25
  ip_protocol       = "tcp"
  ip_range          = "0.0.0.0/0"
}

resource "outscale_security_group_rule" "mail_https" {
  flow              = "Inbound"
  security_group_id = outscale_security_group.mail.security_group_id
  from_port_range   = 443
  to_port_range     = 443
  ip_protocol       = "tcp"
  ip_range          = "0.0.0.0/0"
}

resource "outscale_security_group_rule" "mail_submissions" {
  for_each          = toset(var.mail_client_allowed_ip_ranges)
  flow              = "Inbound"
  security_group_id = outscale_security_group.mail.security_group_id
  from_port_range   = 465
  to_port_range     = 465
  ip_protocol       = "tcp"
  ip_range          = each.value
}

resource "outscale_security_group_rule" "mail_submission" {
  for_each          = toset(var.mail_client_allowed_ip_ranges)
  flow              = "Inbound"
  security_group_id = outscale_security_group.mail.security_group_id
  from_port_range   = 587
  to_port_range     = 587
  ip_protocol       = "tcp"
  ip_range          = each.value
}

resource "outscale_security_group_rule" "mail_imaps" {
  for_each          = toset(var.mail_client_allowed_ip_ranges)
  flow              = "Inbound"
  security_group_id = outscale_security_group.mail.security_group_id
  from_port_range   = 993
  to_port_range     = 993
  ip_protocol       = "tcp"
  ip_range          = each.value
}
