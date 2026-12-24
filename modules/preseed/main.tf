## Salts are kept in state so API key and user password hashes stay stable
## across applies. Both for_each sets are keyed on statically-known map keys:
## users_to_create filters on password values, which are unknown at plan time
## when passwords are generated, so a salt is created for every default user
## whether or not that user ends up seeded.
resource "random_uuid" "api_salt" {
  for_each = toset(keys(var.api_configs))
}

resource "random_uuid" "user_salt" {
  for_each = toset(keys(var.default_users))
}
