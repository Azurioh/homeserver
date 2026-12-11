variable "account_id" {
  type = string
}

variable "zone_id" {
  type = string
}

variable "domain" {
  type = string
}

variable "host_name" {
  type        = string
  description = "Nom de la machine (minuscules, chiffres, tirets)."

  validation {
    condition     = can(regex("^[a-z0-9-]{1,63}$", var.host_name))
    error_message = "host_name : minuscules, chiffres et tirets uniquement."
  }
}

variable "ssh_subdomain" {
  type        = string
  description = "Sous-domaine SSH, ex. ssh-m4 (un seul niveau, couvert par le certificat gratuit)."

  validation {
    condition     = can(regex("^[a-z0-9-]{1,63}$", var.ssh_subdomain))
    error_message = "ssh_subdomain : un seul niveau (pas de point), minuscules, chiffres et tirets."
  }
}

variable "kv_namespace_id" {
  type        = string
  description = "Sortie kv_namespace_id de l'état partagé."
}

variable "owner_policy_id" {
  type        = string
  description = "Sortie owner_policy_id de l'état partagé."
}
