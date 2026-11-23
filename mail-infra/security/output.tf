output "keypair_name" {
  value = outscale_keypair.mail_keypair.keypair_name
}

output "mail_security_group_id" {
  value = outscale_security_group.mail.security_group_id
}
