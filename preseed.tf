#########################################################################################
##                                                                                     ##
##  Kasm DB preseed. Renders the engineering overrides that the database host merges   ##
##  over the default_properties.yaml seed shipped in the Kasm release (extra admin     ##
##  groups and users, API accounts, zones, and a Docker Agent autoscale config with    ##
##  its AWS VM provider config per zone) and, unless var.upload_db_preseed = false,    ##
##  uploads them with merge_preseed.py to the DB backup bucket, where the database     ##
##  (VM userdata or remote DB init) reads them at first boot.                          ##
##                                                                                     ##
##  Wrappers that store the files themselves set upload_db_preseed = false and read    ##
##  the db_preseed_* outputs.                                                          ##
##                                                                                     ##
#########################################################################################

locals {
  ## Passwords baked into the preseed. API account passwords are generated for
  ## each entry in var.api_preseeds (empty by default).
  kasm_passwords = {
    site_admin      = local.siteadmin_password
    workspace_admin = local.workspaceadmin_password
    system_admin    = local.system_password
  }

  ## Read by the VM DB userdata and by modules/remote_db_init; keep them in step.
  db_preseed_dir              = "aws/${local.standard_customer_name}"
  db_preseed_overrides_key    = "${local.db_preseed_dir}/${var.kasm_version}-default_properties-overrides.yaml"
  db_preseed_merge_script_key = "${local.db_preseed_dir}/merge_preseed.py"

  preseed_api_configs = {
    for api, config in var.api_preseeds : api => merge(config, { password = module.api_passwords[api].password })
  }

  ## Kasm 1.20 changed the DB schema. Non-numeric versions (e.g. "develop") are not detected.
  kasm_version_parts = split(".", var.kasm_version)
  kasm_release_is_1_20_plus = try(
    tonumber(local.kasm_version_parts[0]) > 1 || (tonumber(local.kasm_version_parts[0]) == 1 && tonumber(local.kasm_version_parts[1]) >= 20),
    false
  )

  ## Columns Kasm 1.20 dropped. The seed import builds rows with Model(**row), so an unknown
  ## key aborts database initialisation. Empty for 1.19 and earlier.
  kasm_1_20_dropped_seed_columns = local.kasm_release_is_1_20_plus ? {
    autoscale_configs = ["aggressive_scaling", "hooks"]
  } : {}

  ## Kasm 1.20 stores the autoscale enum values in upper case
  kasm_seed_enums = local.kasm_release_is_1_20_plus ? {
    docker_agent = "DOCKER_AGENT"
    kasmvnc      = "KASMVNC"
    } : {
    docker_agent = "Docker Agent"
    kasmvnc      = "KasmVNC"
  }

  ## Where Kasm launches the agents of each zone: the zone's region and one agent subnet.
  ## Kasm's AWS VM provider takes a single subnet, so regional zones use the first AZ's.
  agent_zones = merge(
    {
      for zone in setsubtract(toset(keys(local.lb_zone_outputs)), toset(local.sub_zone_keys)) : zone => {
        region    = zone
        subnet_id = var.agent_type == "private" ? local.private_agent_subnet_ids[zone][0] : local.public_agent_subnet_ids[zone][0]
      }
    },
    {
      for zone, info in local.extra_zones : zone => {
        region    = info.region
        subnet_id = var.agent_type == "private" ? local.private_agent_subnet_ids[info.region][0] : local.public_agent_subnet_ids[info.region][0]
      }
    },
    {
      for lz in local.local_zone_keys : lz => {
        region    = local.local_zone_parent_region[lz]
        subnet_id = local.lz_agent_subnet_ids[local.local_zone_parent_region[lz]][lz]
      }
    }
  )

  ## Seeded per Kasm zone: a Docker Agent autoscale config bound to the zone, each with its own
  ## AWS VM provider config. Kasm is told the full capacity of the agent instance type unless
  ## the overrides say otherwise.
  db_autoscale_config_preseed = {
    for zone, agent in local.agent_zones : "${title(zone)} Docker Agent Autoscale" => {
      agent_cores_override            = coalesce(var.agent_cores_override, data.aws_ec2_instance_type.agent[agent.region].default_vcpus)
      agent_memory_override_gb        = coalesce(var.agent_memory_override_gb, data.aws_ec2_instance_type.agent[agent.region].memory_size / 1024)
      autoscale_type                  = local.kasm_seed_enums.docker_agent
      connection_type                 = local.kasm_seed_enums.kasmvnc
      standby_cores                   = var.agent_standby_cores
      standby_gpus                    = 0
      standby_memory_mb               = var.agent_standby_memory_mb
      downscale_backoff               = 3600
      enabled                         = true
      aws_config_id                   = "${title(zone)} Docker Agent Autoscale Config"
      rotate_servers_in_days          = 14
      rotate_servers_pre_warm_minutes = 30
      server_pool_id                  = "Docker Agents"
      zone_id                         = zone
    }
  }

  ## Kasm's AWS config override for the agents it launches: instance_config is merged into the
  ## EC2 launch request. Agents can read their own tags from instance metadata.
  autoscale_agent_config_override = {
    instance_config = {
      MetadataOptions = {
        InstanceMetadataTags = "enabled"
      }
    }
  }

  db_aws_vm_config_preseed = {
    for zone, agent in local.agent_zones : "${title(zone)} Docker Agent Autoscale Config" => {
      aws_ec2_instance_type      = var.agent_instance_type
      aws_region                 = agent.region
      aws_access_key_id          = module.iam_users["${local.standard_customer_name}-vm-autoscale-user"].iam_access_key_id
      aws_secret_access_key      = module.iam_users["${local.standard_customer_name}-vm-autoscale-user"].iam_access_key_secret
      aws_ec2_ami_id             = local.ami_ids[agent.region][local.tier_architecture["agent"]]
      aws_ec2_security_group_ids = [module.vpc[agent.region].security_group_ids["agent-security-group"]]
      aws_ec2_subnet_id          = agent.subnet_id
      aws_ec2_iam                = local.kasminit_instance_profile
      aws_ec2_private_key        = module.ssh_keys["agent"].ssh_key_info_pem.private_key
      aws_ec2_public_key         = local.agent_ssh_public_key
      startup_script             = local.autoscale_agent_userdata[agent.region]
      max_instances              = var.agent_max_instances
      aws_ec2_ebs_volume_type    = "gp3"
      aws_ec2_ebs_volume_size_gb = var.agent_volume_size
      aws_ec2_config_override    = local.autoscale_agent_config_override
      aws_ec2_custom_tags = {
        Deployment_type = var.deployment_type
        Project_name    = local.standard_customer_name
        Customer_name   = local.standard_customer_name
        Deployed_by     = "Kasm Autoscale"
        Region          = agent.region
        kasm_role       = "agent"
      }
    }
  }
}

## vCPUs and memory of the agent instance type, for the seeded capacity overrides.
data "aws_ec2_instance_type" "agent" {
  for_each = local.all_regions

  instance_type = var.agent_instance_type

  provider = aws.regions[each.key]
}

## One generated password per extra API account requested by the caller.
module "api_passwords" {
  source   = "./modules/passwords"
  for_each = toset(keys(var.api_preseeds))
}

## Renders the engineering overrides. Gated on var.generate_db_preseed.
module "custom_properties" {
  source = "./modules/preseed"
  count  = var.generate_db_preseed ? 1 : 0

  api_configs        = local.preseed_api_configs
  autoscale_configs  = local.db_autoscale_config_preseed
  aws_vm_configs     = local.db_aws_vm_config_preseed
  disable_db_logging = var.disable_db_logging
  domain_name        = var.kasm_domain_name
  dropped_columns    = local.kasm_1_20_dropped_seed_columns
  passwords          = local.kasm_passwords
  server_pools       = { "Docker Agents" = { type = local.kasm_seed_enums.docker_agent } }


  ## The primary zone reuses the package seed's built-in zone id, so the seed overwrites the
  ## "default" zone rather than adding a second one
  zone_config = {
    for zone, settings in local.lb_zone_outputs : zone => merge(settings, zone == var.primary_region ? { zone_id = "$${uuid:zone_id:1}" } : {})
  }
}

## Store the overrides and the merge script where the database picks them up at first boot.
## They hold the autoscale IAM key and the agent SSH private key, so they are written with
## SSE-KMS and stay in the bucket: the database host reads them again when it is rebuilt.
resource "aws_s3_object" "db_preseed_overrides" {
  count = var.generate_db_preseed && var.upload_db_preseed ? 1 : 0

  bucket                 = var.db_backup_bucket_name
  key                    = local.db_preseed_overrides_key
  content                = module.custom_properties[0].engineering_yaml
  server_side_encryption = "aws:kms"
  kms_key_id             = var.db_preseed_kms_key_arn

  provider = aws.regions[var.db_backup_bucket_region]
}

resource "aws_s3_object" "db_preseed_merge_script" {
  count = var.generate_db_preseed && var.upload_db_preseed ? 1 : 0

  bucket                 = var.db_backup_bucket_name
  key                    = local.db_preseed_merge_script_key
  content                = module.custom_properties[0].merge_script
  server_side_encryption = "aws:kms"
  kms_key_id             = var.db_preseed_kms_key_arn

  provider = aws.regions[var.db_backup_bucket_region]
}
