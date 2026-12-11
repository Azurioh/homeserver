# Ressources communes à toutes les machines.
# État : R2, clé « shared.tfstate ». Appliqué à chaque `homeserver setup|update` (idempotent).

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

  # bucket, key et endpoints sont fournis par la CLI (-backend-config).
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

# Le token est lu dans CLOUDFLARE_API_TOKEN.
provider "cloudflare" {}

locals {
  trigger_host = "${var.trigger_subdomain}.${var.domain}"
}

# ---------------------------------------------------------------------
# Policies Access réutilisables
# ---------------------------------------------------------------------
resource "cloudflare_zero_trust_access_policy" "owner" {
  account_id = var.account_id
  name       = "homeserver – propriétaire"
  decision   = "allow"
  include    = [{ email = { email = var.access_email } }]
}

resource "cloudflare_zero_trust_access_policy" "machines" {
  account_id = var.account_id
  name       = "homeserver – machines (bypass, token vérifié par le Worker)"
  decision   = "bypass"
  include    = [{ everyone = {} }]
}

# ---------------------------------------------------------------------
# Worker de secours
# ---------------------------------------------------------------------
resource "random_password" "trigger_secret" {
  length  = 40
  special = false
}

resource "cloudflare_workers_kv_namespace" "trigger" {
  account_id = var.account_id
  title      = "homeserver-trigger"
}

resource "cloudflare_workers_script" "trigger" {
  account_id         = var.account_id
  script_name        = "homeserver-trigger"
  content            = file("${path.module}/../../worker/trigger.js")
  main_module        = "trigger.js"
  compatibility_date = "2026-01-01"

  bindings = [
    {
      type         = "kv_namespace"
      name         = "TRIGGER_KV"
      namespace_id = cloudflare_workers_kv_namespace.trigger.id
    },
    {
      type = "secret_text"
      name = "TRIGGER_SECRET"
      text = random_password.trigger_secret.result
    },
  ]
}

resource "cloudflare_workers_custom_domain" "trigger" {
  account_id = var.account_id
  zone_id    = var.zone_id
  hostname   = local.trigger_host
  service    = cloudflare_workers_script.trigger.script_name
}

# Page de secours : OTP sur ton email.
resource "cloudflare_zero_trust_access_application" "trigger_ui" {
  account_id       = var.account_id
  name             = "homeserver – page de secours"
  type             = "self_hosted"
  domain           = local.trigger_host
  destinations     = [{ type = "public", uri = local.trigger_host }]
  session_duration = "24h"
  policies         = [{ id = cloudflare_zero_trust_access_policy.owner.id, precedence = 1 }]
}

# /poll et /ack : appelés par les machines, sans navigateur.
resource "cloudflare_zero_trust_access_application" "trigger_machines" {
  account_id = var.account_id
  name       = "homeserver – page de secours (machines)"
  type       = "self_hosted"
  domain     = "${local.trigger_host}/poll"
  destinations = [
    { type = "public", uri = "${local.trigger_host}/poll" },
    { type = "public", uri = "${local.trigger_host}/ack" },
  ]
  session_duration = "24h"
  policies         = [{ id = cloudflare_zero_trust_access_policy.machines.id, precedence = 1 }]
}
