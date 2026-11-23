variable "admin_allowed_ip_ranges" {
  type        = list(string)
  description = "List of IP ranges allowed to access SSH (TCP 22) on the mail server"
}

variable "mail_client_allowed_ip_ranges" {
  type        = list(string)
  description = "List of IP ranges allowed to reach authenticated mail submission/IMAP ports (TCP 465, 587, 993)"
  default     = ["0.0.0.0/0"]
}

variable "mail_omi_id" {
  type        = string
  description = "Outscale Machine Image (OMI) ID for the Debian mail server VM"
}

variable "region" {
  type        = string
  description = "Outscale region"
}

variable "team_name" {
  type        = string
  description = "Name of the team instantiating the infrastructure"
}

variable "mail_domain" {
  type        = string
  description = "Primary email domain hosted on the server (e.g. bipme.link)"
}

variable "mail_hostname" {
  type        = string
  default     = "mail"
  description = "Hostname label for the mail server (FQDN becomes <mail_hostname>.<mail_domain>)"
}

variable "environment" {
  type        = string
  default     = "production"
  description = "Deployment environment (e.g. production, staging, development)"
}

variable "service_name" {
  type        = string
  default     = null
  description = "Service tag and resource prefix. If null, defaults to <team_name>.mail"
}

variable "keypair_name" {
  type        = string
  default     = null
  description = "Name of the Outscale keypair to create. If null, defaults to <team_name>_mail_infra_keypair"
}

variable "mail_vm_type" {
  type        = string
  default     = "tinav6.c2r2p2"
  description = "Outscale VM profile for the mail server"
}

variable "mail_root_volume_size" {
  type        = number
  default     = 30
  description = "Root BSU volume size for the mail server in GB (gp2)"
}

variable "ansible_ssh_private_key_file" {
  type        = string
  description = "Path to the SSH private key used for SSH access and Ansible management"
}

variable "net_cidr" {
  type        = string
  default     = "10.30.0.0/16"
  description = "CIDR block for the mail server Outscale Net"
}

variable "subnet_cidr" {
  type        = string
  default     = "10.30.1.0/24"
  description = "CIDR block for the mail server public subnet"
}
