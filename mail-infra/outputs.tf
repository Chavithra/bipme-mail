output "mail_public_ip" {
  value       = module.compute.mail_public_ip
  description = "Public IP (Flexible IP) of the mail server"
}

output "mail_private_ip" {
  value       = module.compute.mail_private_ip
  description = "Private IP of the mail server inside the Outscale Net"
}

output "mail_fqdn" {
  value       = local.mail_fqdn
  description = "Fully qualified domain name of the mail server"
}

output "bootstrap_a_record" {
  value       = "${local.mail_fqdn}. 300 IN A ${module.compute.mail_public_ip}"
  description = "Route53 A record to create before Let's Encrypt TLS-ALPN-01 issuance and Outscale PTR request"
}
