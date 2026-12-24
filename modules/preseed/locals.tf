/*
 * Engineering overrides for a Kasm default_properties.yaml DB preseed.
 *
 * This module does not build the full default_properties.yaml - the
 * default_properties.yaml seed shipped inside the Kasm release package
 * provides all version-specific defaults. The locals below only describe the
 * engineering deltas, which merge_preseed.py merges over the packaged seed.
 *
 * Identity fields use ${uuid:...} tokens instead of generated UUIDs.
 * merge_preseed.py resolves every unique token in the merged document to a
 * single generated UUID, so rows that share a token (e.g. a zone and the
 * autoscale config that references it) stay consistent.
 */
locals {
  ## Create simple lists of users and groups to create from variables
  users_to_create  = [for key, value in var.passwords : key if value != "" && contains(keys(var.default_users), key)]
  groups_to_create = distinct(flatten([for key, value in var.default_users : value.groups if contains(local.users_to_create, key)]))
  new_groups       = [for group in local.groups_to_create : group if !contains(keys(var.package_group_ids), group)]

  ## Identity tokens for the rows this module adds, plus references to rows
  ## that already exist in the package seed file
  group_ids = merge(
    var.package_group_ids,
    { for group in local.new_groups : group => "$${uuid:group_id:${group}}" }
  )
  user_ids = merge(
    var.package_user_ids,
    { for user in local.users_to_create : user => "$${uuid:user_id:${user}}" }
  )

  ## API settings to use
  api_configs = {
    for name, config in var.api_configs : name => {
      api_id              = "$${uuid:api_id:${name}}"
      api_key             = config.api_key
      api_key_secret_hash = sha256("${config.password}${random_uuid.api_salt[name].result}")
      created             = "$${datetime:utcnow}"
      enabled             = config.enabled
      expires             = config.expires
      name                = config.name
      read_only           = config.read_only
      salt                = random_uuid.api_salt[name].result
    }
  }

  ## Create a list of objects of the user data with salt, user_id, and PW hash
  users = [for user in local.users_to_create : {
    created           = var.default_users[user].created
    crypt_password    = "$${crypt:password:${var.default_users[user].index}}"
    crypt_salt        = "$${crypt:salt:${var.default_users[user].index}}"
    password_set_date = var.default_users[user].password_set_date
    pw_hash           = var.default_users[user].pw_hash == null ? sha256("${var.passwords[user]}${random_uuid.user_salt[user].result}") : var.default_users[user].pw_hash
    realm             = var.default_users[user].realm
    salt              = random_uuid.user_salt[user].result
    user_id           = local.user_ids[user]
    username          = var.default_users[user].username
  }]

  ## Groups: full rows for the groups this module creates, plus priority overrides for
  ## the groups built into the package seed. merge_preseed.py matches group rows by
  ## name, so an override row changes only the columns it lists.
  groups = concat(
    [for group in local.new_groups : {
      description  = var.default_groups[group].description
      group_id     = local.group_ids[group]
      is_system    = var.default_groups[group].is_system
      name         = var.default_groups[group].name
      priority     = var.default_groups[group].priority
      program_data = var.default_groups[group].program_data
    }],
    [for name, priority in var.builtin_group_priorities : {
      name     = name
      priority = priority
    }]
  )

  ## Group memberships for created users and for package seed users
  user_groups = concat(
    flatten([for user, values in var.default_users : [
      for group in values.groups : {
        group_id = local.group_ids[group]
        user_id  = local.user_ids[user]
      }
    ] if contains(local.users_to_create, user)]),
    flatten([for user, groups in var.package_user_memberships : [
      for group in groups : {
        group_id = local.group_ids[group]
        user_id  = local.user_ids[user]
      } if contains(keys(local.group_ids), group) && contains(keys(local.user_ids), user)
    ]])
  )

  api_permissions = flatten([for name, config in var.api_configs : [
    for permission in config.permissions : {
      api_id              = "$${uuid:api_id:${name}}"
      group_id            = null
      group_permission_id = "$${uuid:group_permission_id:${name}:${permission}}"
      permission_id       = local.kasm_permissions[permission].id
    }
  ]])

  group_permissions = flatten([for group, values in var.default_groups : [
    for permission in values.permissions : {
      api_id              = null
      group_id            = local.group_ids[group]
      group_permission_id = "$${uuid:group_permission_id:${group}:${permission}}"
      permission_id       = local.kasm_permissions[permission].id
    }
  ] if contains(local.groups_to_create, group)])

  ## Kasm global settings overrides, merged into the package seed by name
  settings_overrides = merge(
    var.settings_overrides,
    var.disable_db_logging ? { log_retention = "0" } : {}
  )
  settings = [for name, value in local.settings_overrides : {
    name  = name
    value = value
  }]

  ## Per-group settings, both for the groups this module creates and for
  ## groups that already exist in the package seed file. merge_preseed.py
  ## merges rows by (name, group_id), so package rows are overridden and new
  ## rows are appended.
  group_settings = flatten([
    [for group, values in var.default_groups : [
      for name, setting in coalesce(values.settings, {}) : merge(
        {
          group_id         = local.group_ids[group]
          group_setting_id = "$${uuid:group_setting_id:${group}:${name}}"
          name             = name
          value            = setting.value
          value_type       = setting.value_type != null ? setting.value_type : try(var.group_settings_catalog[name].value_type, null)
        },
        try({ description = var.group_settings_catalog[name].description }, {})
      )
    ] if contains(local.groups_to_create, group)],
    [for group, settings in var.package_group_settings : [
      for name, setting in settings : merge(
        {
          group_id         = local.group_ids[group]
          group_setting_id = "$${uuid:group_setting_id:${group}:${name}}"
          name             = name
          value            = setting.value
          value_type       = setting.value_type != null ? setting.value_type : try(var.group_settings_catalog[name].value_type, null)
        },
        try({ description = var.group_settings_catalog[name].description }, {})
      )
    ]],
    [for name, setting in var.group_settings_overrides : merge(
      {
        group_id         = null
        group_setting_id = "$${uuid:group_setting_id:global:${name}}"
        name             = name
        value            = setting.value
        value_type       = setting.value_type != null ? setting.value_type : try(var.group_settings_catalog[name].value_type, null)
      },
      try({ description = var.group_settings_catalog[name].description }, {})
    )]
  ])

  autoscale_configs = {
    for autoscale_name, autoscale_value in var.autoscale_configs : autoscale_name => merge(
      { for k, v in autoscale_value : k => v if !contains(concat(["agent_memory_override_gb", "standby_memory_mb"], try(var.dropped_columns["autoscale_configs"], [])), k) },
      {
        autoscale_config_id         = "$${uuid:autoscale_config_id:${autoscale_name}}"
        autoscale_config_name       = autoscale_name
        aws_config_id               = local.aws_vm_configs[autoscale_value.aws_config_id].aws_config_id
        server_pool_id              = local.server_pools[autoscale_value.server_pool_id].server_pool_id
        zone_id                     = local.zone_configs[autoscale_value.zone_id].zone_id
        agent_memory_override_bytes = autoscale_value.agent_memory_override_gb * 1073741824
        standby_memory_bytes        = autoscale_value.standby_memory_mb * 1048576
      }
    )
  }

  aws_vm_configs = {
    for config_name, config_value in var.aws_vm_configs : config_name => merge(
      { for k, v in config_value : k => v if !contains(concat(["aws_ec2_ebs_volume_size_gb"], try(var.dropped_columns["aws_configs"], [])), k) },
      {
        aws_config_id                 = "$${uuid:aws_config_id:${config_name}}"
        config_name                   = config_name
        aws_ec2_ebs_volume_size_bytes = config_value.aws_ec2_ebs_volume_size_gb * 1073741824
      }
    )
  }

  server_pools = {
    for server_pool_name, server_pool_config in var.server_pools : server_pool_name => {
      server_assignment_enabled = false
      server_pool_id            = "$${uuid:server_pool_id:${server_pool_name}}"
      server_pool_name          = server_pool_name
      server_pool_type          = server_pool_config.type
    }
  }

  zone_configs = {
    for zone_name, zone_info in var.zone_config : zone_name => merge(
      { for k, v in zone_info : k => v if !contains(try(var.dropped_columns["zones"], []), k) },
      {
        # A caller-supplied zone_id wins (the root passes the package's ${uuid:zone_id:1} for
        # the management zone so it overwrites the built-in "default" zone); otherwise each
        # zone gets its own placeholder.
        zone_id = zone_info.zone_id != "" ? zone_info.zone_id : "$${uuid:zone_id:${zone_name}}"
      }
    )
  }

  ## Combine all locals and variables into the engineering overrides that
  ## merge_preseed.py merges over the packaged seed file. alembic_version is
  ## intentionally absent - merge_preseed.py always prefers the package value.
  engineering_properties = merge(
    {
      api_configs       = values(local.api_configs)
      autoscale_configs = values(local.autoscale_configs)
      aws_configs       = values(local.aws_vm_configs)
      groups            = local.groups
      group_permissions = concat(local.api_permissions, local.group_permissions)
      group_settings    = local.group_settings
      server_pools      = values(local.server_pools)
      settings          = local.settings
      user_groups       = local.user_groups
      users             = local.users
      zones             = values(local.zone_configs)
    },
    var.extra_engineering_properties
  )

  engineering_yaml = yamlencode(local.engineering_properties)
}
