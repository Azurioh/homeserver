variable "account_id" {
  type        = string
  description = "ID du compte Cloudflare (déduit du domaine par la CLI)."
}

variable "zone_id" {
  type        = string
  description = "ID de la zone DNS."
}

variable "domain" {
  type        = string
  description = "Domaine géré par Cloudflare, ex. exemple.fr."
}

variable "access_email" {
  type        = string
  description = "Email autorisé par Cloudflare Access (OTP)."
}

variable "trigger_subdomain" {
  type        = string
  default     = "trigger"
  description = "Sous-domaine de la page de secours."
}
