variable "mail_public_ip" {
  type = string
}

variable "mail_private_ip" {
  type = string
}

variable "mail_domain" {
  type = string
}

variable "mail_fqdn" {
  type = string
}

variable "admin_allowed_ip_ranges" {
  type = list(string)
}

variable "ansible_ssh_private_key_file" {
  type = string
}
