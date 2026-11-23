output "mail_public_ip" {
  value       = outscale_public_ip.mail_ip.public_ip
  description = "Public IP (Flexible IP) of the mail server"
}

output "mail_private_ip" {
  value       = outscale_vm.mail.private_ip
  description = "Private IP of the mail server"
}
