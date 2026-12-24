locals {
  waf_name = {
    for region in local.compute_regions : region => "${local.standard_customer_name}-${region}-waf"
  }
}

module "waf" {
  source = "./modules/waf"
  for_each = {
    for region in local.compute_regions : region => region
    if var.deploy_waf
  }

  name        = local.waf_name[each.key]
  description = "${each.key} WAF"
  load_balancer_arns = {
    "${each.key}-public-lb" = module.public_load_balancers[each.key].lb_arn
  }
  admin_bypass_ips          = var.waf_bypass_ips
  detect_only               = var.waf_default_action == "inspect"
  enable_rate_limiting      = var.enable_waf_rate_limiting
  maintenance_mode          = var.kasm_maintenance_mode
  maintenance_url           = var.maintenance_url
  restrict_admin_access     = var.restrict_admin_access
  enable_logging            = var.enable_waf_logging
  log_retention_days        = var.waf_log_retention_days
  ip_block_lists            = var.waf_ip_block_lists
  global_ip_allow_list_name = var.waf_global_ip_allow_list_name
  global_ip_block_list_name = var.waf_global_ip_block_list_name
  extra_rule_group_arns     = lookup(var.waf_extra_rule_group_arns, each.key, {})
  waf_s3_bucket_arn         = ""

  providers = {
    aws = aws.regions[each.key]
  }
}
