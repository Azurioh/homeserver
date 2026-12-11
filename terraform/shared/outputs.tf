output "kv_namespace_id" {
  value = cloudflare_workers_kv_namespace.trigger.id
}

output "owner_policy_id" {
  value = cloudflare_zero_trust_access_policy.owner.id
}

output "trigger_url" {
  value = "https://${local.trigger_host}"
}

output "trigger_secret" {
  value     = random_password.trigger_secret.result
  sensitive = true
}
