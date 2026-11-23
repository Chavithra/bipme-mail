variable "admin_allowed_ip_ranges" {
  type = list(string)
}

variable "mail_client_allowed_ip_ranges" {
  type = list(string)
}

variable "mail_net_id" {
  type = string
}

variable "service_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "keypair_name" {
  type = string
}

variable "ansible_ssh_private_key_file" {
  type = string
}
