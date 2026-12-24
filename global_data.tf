data "aws_caller_identity" "this" {
  provider = aws.regions[var.primary_region]
}

data "aws_ami" "instance" {
  for_each = local.all_regions

  most_recent = true
  name_regex  = var.vm_instance_lookups[(var.image_type)].image_regex
  owners      = [var.vm_instance_lookups[(var.image_type)].account_id]
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  provider = aws.regions[each.key]
}

## ARM images, looked up only when a tier uses an ARM instance type
data "aws_ami" "instance_arm" {
  for_each = contains(values(local.tier_architecture), "arm64") ? local.all_regions : toset([])

  most_recent = true
  name_regex  = var.vm_instance_lookups[(var.image_type)].arm_image_regex
  owners      = [var.vm_instance_lookups[(var.image_type)].account_id]
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
  filter {
    name   = "architecture"
    values = ["arm64"]
  }

  ## Without a name pattern the lookup would take any ARM image the owner has
  lifecycle {
    precondition {
      condition     = var.vm_instance_lookups[(var.image_type)].arm_image_regex != null
      error_message = "An ARM instance type needs arm_image_regex in vm_instance_lookups for image_type \"${var.image_type}\"."
    }
  }

  provider = aws.regions[each.key]
}

locals {
  ## Graviton families carry a "g" after the generation number (t4g, c7gn, m6gd); a1 is the exception
  arm_instance_type_pattern = "^(a1|[a-z]+[0-9]+g)"

  ## Architecture of each tier's instance type, which selects its image
  tier_architecture = {
    for tier, instance_type in {
      webapp     = var.webapp_instance_type
      cpx        = var.cpx_instance_type
      proxy      = var.proxy_instance_type
      database   = var.db_instance_type
      db_init    = var.remote_db_init_instance_type
      clickhouse = var.clickhouse_instance_type
      bastion    = var.bastion_instance_type
      agent      = var.agent_instance_type
    } : tier => can(regex(local.arm_instance_type_pattern, instance_type)) ? "arm64" : "x86_64"
  }

  ## Image id per region and architecture
  ami_ids = {
    for region in local.all_regions : region => {
      x86_64 = data.aws_ami.instance[region].id
      arm64  = try(data.aws_ami.instance_arm[region].id, null)
    }
  }
}

data "aws_ami" "windows" {
  for_each = local.windows_regions

  most_recent = true
  name_regex  = var.vm_instance_lookups["windows"].image_regex
  owners      = [var.vm_instance_lookups["windows"].account_id]
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  provider = aws.regions[each.key]
}
