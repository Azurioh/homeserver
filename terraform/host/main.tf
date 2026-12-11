# Ressources propres à une machine.
# État : R2, clé « hosts/<nom>.tfstate ». Une machine ne touche jamais l'état d'une autre.

terraform {
  required_version = ">= 1.10"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "s3" {
    region                      = "auto"
    use_path_style              = true
    use_lockfile                = true
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
  }
}

provider "cloudflare" {}

locals {
  ssh_host = "${var.ssh_subdomain}.${var.domain}"
}

# ---------------------------------------------------------------------
# Tunnel + route SSH
# ---------------------------------------------------------------------
resource "cloudflare_zero_trust_tunnel_cloudflared" "this" {
  account_id = var.account_id
  name       = var.host_name
  config_src = "cloudflare"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "this" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.this.id

  config = {
    ingress = [
      { hostname = local.ssh_host, service = "ssh://localhost:22" },
      { service = "http_status:404" },
    ]
  }
}

resource "cloudflare_dns_record" "ssh" {
  zone_id = var.zone_id
  name    = local.ssh_host
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.this.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
  comment = "homeserver – SSH de ${var.host_name}"
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "this" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

# Le sous-domaine SSH n'est joignable qu'après OTP sur ton email.
resource "cloudflare_zero_trust_access_application" "ssh" {
  account_id       = var.account_id
  name             = "homeserver – SSH ${var.host_name}"
  type             = "self_hosted"
  domain           = local.ssh_host
  destinations     = [{ type = "public", uri = local.ssh_host }]
  session_duration = "24h"
  policies         = [{ id = var.owner_policy_id, precedence = 1 }]
}

# ---------------------------------------------------------------------
# Inscription auprès du Worker de secours
# ---------------------------------------------------------------------
resource "random_password" "poll_token" {
  length  = 48
  special = false
}

resource "cloudflare_workers_kv" "host" {
  account_id   = var.account_id
  namespace_id = var.kv_namespace_id
  key_name     = "host:${var.host_name}"
  value        = jsonencode({ token_sha256 = sha256(random_password.poll_token.result) })
}
