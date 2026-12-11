output "ssh_hostname" {
  value = local.ssh_host
}

output "tunnel_id" {
  value = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

output "tunnel_token" {
  value     = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
  sensitive = true
}

output "poll_token" {
  value     = random_password.poll_token.result
  sensitive = true
}
