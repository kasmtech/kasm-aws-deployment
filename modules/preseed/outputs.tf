output "engineering_yaml" {
  description = "Engineering overrides YAML that merge_preseed.py merges over the seed in the Kasm release"
  value       = local.engineering_yaml
  sensitive   = true
}

output "engineering_yaml_sha256" {
  description = "SHA-256 of the engineering overrides YAML, verified on the database host after download"
  value       = sha256(local.engineering_yaml)
  sensitive   = true
}

output "merge_script" {
  description = "Content of merge_preseed.py"
  value       = file("${path.module}/merge_preseed.py")
}

output "merge_script_sha256" {
  description = "SHA-256 of merge_preseed.py, verified on the database host after download"
  value       = filesha256("${path.module}/merge_preseed.py")
}

output "api_credentials" {
  description = "Key and generated password of each seeded API account, keyed like api_configs"
  value = {
    for api, config in var.api_configs : api => {
      name     = config.name
      api_key  = config.api_key
      password = config.password
    }
  }
  sensitive = true
}
