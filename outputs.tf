#########################################################################################
##                                                                                     ##
##  Output contract. A wrapping module can consume these to drive its own side         ##
##  effects (e.g. storing credentials in a secrets manager, uploading the preseed).    ##
##  Standalone deployments may ignore them. Credential-bearing outputs are sensitive.  ##
##                                                                                     ##
#########################################################################################

#######################################
##           Identity / sets         ##
#######################################

output "standard_customer_name" {
  description = "Normalized customer name used in resource naming."
  value       = local.standard_customer_name
}

output "all_regions" {
  description = "Active deployment regions."
  value       = local.all_regions
}

output "windows_regions" {
  description = "Regions with Windows agent support enabled."
  value       = local.windows_regions
}

output "local_zone_pairs" {
  description = "Resolved (region, local-zone) pairs for LZ agent placement."
  value       = local.local_zone_pairs
}

output "kasminit_role_name" {
  description = "IAM role name attached to autoscale-launched agents."
  value       = local.kasminit_role_name
}

#######################################
##           SSH key material        ##
#######################################

output "ssh_key_public_keys" {
  description = "Per-role SSH public keys (role => public_key)."
  value       = { for k, v in module.ssh_keys : k => v.ssh_key_info.public_key }
}

output "ssh_key_private_keys" {
  description = "Per-role SSH private keys (role => private_key)."
  value       = { for k, v in module.ssh_keys : k => v.ssh_key_info.private_key }
  sensitive   = true
}

output "agent_ssh_public_key" {
  description = "Agent SSH public key used by autoscale launch configs."
  value       = local.agent_ssh_public_key
}

output "agent_ssh_pem_public_key" {
  description = "Agent SSH public key in PEM format."
  value       = module.ssh_keys["agent"].ssh_key_info_pem.public_key
}

output "agent_ssh_pem_private_key" {
  description = "Agent SSH private key in PEM format."
  value       = module.ssh_keys["agent"].ssh_key_info_pem.private_key
  sensitive   = true
}

#######################################
##        Autoscale IAM user         ##
#######################################

output "autoscale_iam_access_key_id" {
  description = "Access key ID for the VM autoscale IAM user."
  value       = module.iam_users["${local.standard_customer_name}-vm-autoscale-user"].iam_access_key_id
}

output "autoscale_iam_access_key_secret" {
  description = "Secret access key for the VM autoscale IAM user."
  value       = module.iam_users["${local.standard_customer_name}-vm-autoscale-user"].iam_access_key_secret
  sensitive   = true
}

#######################################
##      Networking / compute IDs     ##
#######################################

output "vpc_security_group_ids" {
  description = "Per-region map of security-group-name => id."
  value       = { for r in local.all_regions : r => module.vpc[r].security_group_ids }
}

output "nat_public_ips" {
  description = "Per-region NAT gateway public IPs (used by add-on consumers to allow egress)."
  value       = { for r in local.all_regions : r => module.vpc[r].nat_public_ips }
}

output "agent_ami_ids" {
  description = "Per-region resolved agent AMI id."
  value       = { for r in local.all_regions : r => local.ami_ids[r][local.tier_architecture["agent"]] }
}

output "windows_ami_ids" {
  description = "Per-windows-region resolved Windows AMI id."
  value       = { for r in local.windows_regions : r => data.aws_ami.windows[r].id }
}

output "public_agent_subnet_ids" {
  description = "Per-region public agent subnet ids."
  value       = local.public_agent_subnet_ids
}

output "kasm_otel_enabled" {
  description = "Whether the Kasm 1.20 OpenTelemetry wiring is on."
  value       = local.kasm_otel_enabled
}

output "kasm_zones" {
  description = "Kasm zone name per zone key (region, extra zone or Local Zone)."
  value       = { for zone, settings in local.lb_zone_outputs : zone => settings.zone_name }
}

output "private_agent_subnet_ids" {
  description = "Per-region private agent subnet ids."
  value       = local.private_agent_subnet_ids
}

output "public_windows_subnet_ids" {
  description = "Per-region public Windows subnet ids."
  value       = local.public_windows_subnet_ids
}

output "private_windows_subnet_ids" {
  description = "Per-region private Windows subnet ids."
  value       = local.private_windows_subnet_ids
}

output "lz_agent_subnet_ids" {
  description = "Per-region per-local-zone agent subnet ids."
  value       = local.lz_agent_subnet_ids
}

output "autoscale_agent_config_override" {
  description = "Kasm AWS config override for the agents Kasm launches."
  value       = local.autoscale_agent_config_override
}

#######################################
##            Userdata               ##
#######################################

output "autoscale_agent_userdata" {
  description = "Per-region rendered autoscale agent userdata."
  value       = local.autoscale_agent_userdata
  sensitive   = true

  precondition {
    condition     = alltrue([for script in values(local.autoscale_agent_userdata) : length(script) <= local.agent_userdata_max_length])
    error_message = "The agent startup script must render to at most ${local.agent_userdata_max_length} characters to fit EC2 user data."
  }
}

output "windows_user_data" {
  description = "Rendered Windows agent userdata."
  value       = local.public_windows_user_data
}

#######################################
##           Credentials             ##
#######################################

output "kasm_credentials" {
  description = "Generated Kasm passwords/tokens, for callers that store them in their own secrets store."
  value = {
    admin          = local.admin_password
    database       = local.database_password
    manager        = local.manager_token
    service        = local.service_token
    siteadmin      = local.siteadmin_password
    system         = local.system_password
    user           = local.user_password
    workspaceadmin = local.workspaceadmin_password
  }
  sensitive = true
}

output "system_credentials_to_upload" {
  description = "System credential grouping (database/service/manager)."
  value       = local.system_credentials_to_upload
  sensitive   = true
}

output "user_credentials_to_upload" {
  description = "User credential grouping (admin/siteadmin/system/user/workspaceadmin)."
  value       = local.user_credentials_to_upload
  sensitive   = true
}

#######################################
##          DB preseed               ##
#######################################

## Callers that set upload_db_preseed = false store these two files under the two keys.
output "db_preseed_overrides_yaml" {
  description = "DB preseed overrides YAML (null when generate_db_preseed = false)."
  value       = try(module.custom_properties[0].engineering_yaml, null)
  sensitive   = true
}

output "db_preseed_overrides_key" {
  description = "Bucket key the database reads the DB preseed overrides from."
  value       = local.db_preseed_overrides_key
}

output "db_preseed_merge_script" {
  description = "merge_preseed.py content (null when generate_db_preseed = false)."
  value       = try(module.custom_properties[0].merge_script, null)
}

output "db_preseed_merge_script_key" {
  description = "Bucket key the database reads merge_preseed.py from."
  value       = local.db_preseed_merge_script_key
}

output "api_credentials" {
  description = "Key and generated password of each seeded API account, keyed like api_preseeds."
  value       = try(module.custom_properties[0].api_credentials, {})
  sensitive   = true
}

#########################################################################################
##                                                                                     ##
##  Add-on enablement surface. Lets a caller (e.g. a wrapping module) deploy extra    ##
##  webapp zones into this deployment's load balancers and DNS: inject TGs/rules via   ##
##  the var.additional_* inputs, then read the resulting ARNs + placement + LB/DNS     ##
##  identifiers back from here to attach an ASG and create Route53 records.            ##
##                                                                                     ##
#########################################################################################

#######################################
##        Placement / naming         ##
#######################################

output "webapp_placement_resolved" {
  description = "Resolved placement region per zone (zone => region)."
  value       = local.webapp_placement_resolved
}

output "webapp_placement_regions" {
  description = "Set of AWS regions receiving webapp deployments."
  value       = local.webapp_placement_regions
}

output "webapp_subnet_ids_by_region" {
  description = "Per-region webapp subnet ids."
  value       = local.webapp_subnet_ids_by_region
}

output "resource_name_prefix" {
  description = "Common resource-name prefix used by this deployment."
  value       = local.resource_name_prefix
}

output "ssh_key_name" {
  description = "EC2 key-pair name used by launched instances."
  value       = local.ssh_key_name
}

output "webapp_instance_profile_name" {
  description = "IAM instance profile name for webapp/manager instances."
  value       = module.webapp_role.instance_profile_name
}

#######################################
##            DNS / domain           ##
#######################################

output "private_domain" {
  description = "Private DNS domain used for internal records."
  value       = local.private_domain
}

output "route53_public_zone_id" {
  description = "Public Route53 hosted zone id."
  value       = local.route53_public_zone_id
}

output "private_zone_id" {
  description = "Private Route53 hosted zone id."
  value       = aws_route53_zone.private_zone.zone_id
}

#######################################
##         Public load balancers     ##
#######################################

output "public_lb_dns_names" {
  description = "Per-region public ALB DNS name."
  value       = { for r in local.compute_regions : r => module.public_load_balancers[r].lb_dns_name }
}

output "public_lb_zone_ids" {
  description = "Per-region public ALB hosted zone id."
  value       = { for r in local.compute_regions : r => module.public_load_balancers[r].lb_zone_id }
}

output "public_lb_target_group_arns_by_name" {
  description = "Per-region public ALB target-group ARNs keyed by TG name."
  value       = local.public_target_group_arns_by_name
}

#######################################
##         Private load balancers    ##
#######################################

output "private_lb_dns_name" {
  description = "Primary private ALB DNS name."
  value       = module.private_load_balancer.lb_dns_name
}

output "private_lb_zone_id" {
  description = "Primary private ALB hosted zone id."
  value       = module.private_load_balancer.lb_zone_id
}

output "private_lb_target_group_arns_by_name" {
  description = "Primary private ALB target-group ARNs keyed by TG name."
  value       = local.private_target_group_arns_by_name
}

output "private_lb_regional_dns_names" {
  description = "Per-placement-region private ALB DNS names (non-primary placements only)."
  value       = { for r, m in module.private_load_balancers_regional : r => m.lb_dns_name }
}

output "private_lb_regional_zone_ids" {
  description = "Per-placement-region private ALB hosted zone ids (non-primary placements only)."
  value       = { for r, m in module.private_load_balancers_regional : r => m.lb_zone_id }
}

output "private_lb_regional_target_group_arns_by_name" {
  description = "Per-placement-region private ALB target-group ARNs keyed by TG name (non-primary placements only)."
  value       = { for r, m in module.private_load_balancers_regional : r => m.target_group_arns_by_name }
}

output "bastion_public_ip" {
  description = "Bastion public IP; null without a bastion"
  value       = one(module.bastion_instance[*].public_ip)
}

## Deployment summary

output "aws_account_id" {
  description = "AWS account the deployment lives in"
  value       = data.aws_caller_identity.this.account_id
}

output "region_kasm_zone_names" {
  description = "Kasm zone name per deployment region: aws-<region> unless aws_to_kasm_zone_map overrides it"
  value       = local.region_kasm_zone_names
}

output "route53_zone_name" {
  description = "Public Route53 hosted zone name (the Kasm domain)"
  value       = var.kasm_domain_name
}

output "route53_name_servers" {
  description = "Public zone name servers (only populated when create_route53_zone = true)"
  value       = var.create_route53_zone ? aws_route53_zone.public_zone[0].name_servers : []
}

output "route53_parent_zone_id" {
  description = "Parent zone id holding the NS delegation (only populated when parent_dns_zone_name is set)"
  value       = local.delegate_ns_to_parent ? data.aws_route53_zone.parent[0].zone_id : null
}

output "route53_public_lb_dns_records" {
  description = "A records for the regional public load balancers (region => fqdn); only with more than one webapp placement region"
  value       = { for region, record in aws_route53_record.public_lb_dns_records : region => record.fqdn }
}

output "route53_upstream_auth_dns_records" {
  description = "Per-zone public A records the zone's upstream auth and host routing use (zone key => fqdn)"
  value       = { for zone, mod in module.kasm_zone : zone => mod.public_lb_record_fqdn if mod.public_lb_record_fqdn != null }
}

output "route53_query_log_group_name" {
  description = "CloudWatch Logs group (us-east-1, DNS account) receiving Route53 query logs (only populated when query logging is enabled)"
  value       = local.route53_query_logging ? aws_cloudwatch_log_group.route53_query_log[0].name : null
}

output "clickhouse_private_hostnames" {
  description = "Private DNS hostname of the Kasm 1.20+ dedicated ClickHouse node per region (empty when deploy_clickhouse is false)"
  value       = var.deploy_clickhouse ? { (var.primary_region) = local.clickhouse_private_hostname } : {}
}

output "otel_collector_hostnames" {
  description = "Hostname remote OTel collectors forward to (TCP 4317) per zone key (empty when the Kasm 1.20 OTel wiring is off)"
  value       = local.kasm_otel_enabled ? local.otel_collector_hostname : {}
}

output "kasm_zone_details" {
  description = "Kasm zones by zone key: AWS region, zone name, and the private LB alias the zone's agents and CPX reach its managers through"
  value = {
    for zone, settings in local.lb_zone_outputs : zone => {
      region                = lookup(local.sub_zone_parent_region, zone, zone)
      zone_name             = settings.zone_name
      upstream_auth_address = settings.upstream_auth_address
    }
  }
}
