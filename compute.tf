locals {

  public_lb_urls = {
    for region in local.compute_regions : region => module.public_load_balancers[region].lb_dns_name
  }

  ## Primary private LB target-group ARNs, by TG name. Exposed for consumers
  ## (e.g. a wrapping module's add-on zones, which resolve per-zone private TG
  ## ARNs from this + private_load_balancers_regional via module outputs).
  private_target_group_arns_by_name = module.private_load_balancer.target_group_arns_by_name

  public_target_group_arns_by_name = {
    for region in local.compute_regions :
    region => module.public_load_balancers[region].target_group_arns_by_name
  }

  public_windows_user_data = file("${local.userdata_dir}/${var.windows_userdata_file}")

  ## Agent startup script handed to Kasm AutoScale. The template is rendered
  ## twice (templatefile() here, then Kasm's {placeholder} substitution at
  ## launch), so the source intentionally doubles non-Kasm braces — see the
  ## header comment in the script before changing its brace escaping.
  autoscale_agent_userdata_rendered = {
    for region in local.all_regions : region =>
    templatefile("${local.userdata_dir}/${var.agent_userdata_file}", merge(var.userdata_template_vars, local.otel_remote_template_vars[region], {
      ADDITIONAL_AGENT_INSTALL_ARGS = var.agent_additional_install_arguments
      CUSTOMER_ENV                  = var.kasm_domain_name
      CUSTOMER_NAME                 = local.standard_customer_name
      DEPLOYMENT_DOMAIN             = var.kasm_domain_name
      DEPLOYMENT_TYPE               = var.deployment_type
      IMAGE_TYPE                    = var.image_type
      DOCKER_LOGIN                  = tostring(var.docker_login)
      INSTALL_SYSBOX                = tostring(var.install_sysbox)
      KASM_STIG_OVERRIDE            = var.kasm_stig_url
      KASM_VERSION                  = var.kasm_version
      KASM_DOWNLOAD_URL             = var.kasm_download_url
      NFS_ENABLED                   = var.deploy_nfs
      SM_REGION                     = var.primary_region
      SM_SYSTEM_CRED_ID             = local.sm_system_cred_arn
      NFS_PROFILE_PATH              = var.nfs_profile_path
      NFS_URL                       = var.deploy_nfs ? module.nfs[region].nfs_url : ""
      PROJECT_NAME                  = local.standard_customer_name
    }))
  }

  ## Kasm sends the script to EC2 as plain text, so comment and blank lines are dropped to
  ## keep it under the user data limit
  autoscale_agent_userdata = {
    for region, script in local.autoscale_agent_userdata_rendered : region => join("\n", [
      for line in split("\n", script) : line
      if !can(regex("^\\s*(#([#\\s].*)?)?$", line))
    ])
  }

  ## EC2 limits user data to 16384 bytes; the margin is for the values Kasm fills in at launch
  agent_userdata_max_length = 16000

  cpx_userdata = {
    for region in local.all_regions : region =>
    base64encode(templatefile("${local.userdata_dir}/${var.cpx_userdata_file}", merge(var.userdata_template_vars, local.otel_remote_template_vars[region], {
      ADDITIONAL_CPX_INSTALL_ARGS = var.cpx_additional_install_arguments
      CUSTOMER_ENV                = var.kasm_domain_name
      CUSTOMER_NAME               = local.standard_customer_name
      DEPLOYMENT_DOMAIN           = var.kasm_domain_name
      DEPLOYMENT_TYPE             = var.deployment_type
      IMAGE_TYPE                  = var.image_type
      DOCKER_LOGIN                = tostring(var.docker_login)
      KASM_DOWNLOAD_URL           = var.kasm_download_url
      SM_REGION                   = var.primary_region
      SM_SYSTEM_CRED_ID           = local.sm_system_cred_arn
      KASM_STIG_OVERRIDE          = var.kasm_stig_url
      KASM_VERSION                = var.kasm_version
      KASM_ZONE_NAME              = local.region_kasm_zone_names[region]
      PRIVATE_LB_HOSTNAME         = "${region}.${local.private_domain}"
      PROJECT_NAME                = local.standard_customer_name
    })))
  }

  proxy_userdata = {
    for region in var.secondary_regions : region => base64encode(templatefile("${local.userdata_dir}/${var.proxy_userdata_file}", merge(var.userdata_template_vars, local.otel_remote_template_vars[region], {
      ADDITIONAL_PROXY_INSTALL_ARGS = var.proxy_additional_install_arguments
      CUSTOMER_ENV                  = var.kasm_domain_name
      CUSTOMER_NAME                 = local.standard_customer_name
      DEPLOYMENT_DOMAIN             = var.kasm_domain_name
      DEPLOYMENT_TYPE               = var.deployment_type
      DOCKER_LOGIN                  = tostring(var.docker_login)
      EXTRA_SSL_CERT                = ""
      EXTRA_SSL_KEY                 = ""
      IMAGE_TYPE                    = var.image_type
      KASM_DOWNLOAD_URL             = var.kasm_download_url
      KASM_STIG_OVERRIDE            = var.kasm_stig_url
      KASM_VERSION                  = var.kasm_version
      KASM_ZONE_NAME                = local.region_kasm_zone_names[region]
      PROJECT_NAME                  = local.standard_customer_name
      PUBLIC_LB_HOSTNAME            = "${region}.private.${var.kasm_domain_name}"
      REGION_PROXY_DOMAIN_NAME      = "${region}-proxy-lb.${var.kasm_domain_name}"
      SM_REGION                     = var.primary_region
      SM_SYSTEM_CRED_ID             = local.sm_system_cred_arn
    })))
  }

  ## gzip: the bundled webapp script is close to EC2's 16 KB user data limit; cloud-init
  ## decompresses it (same approach as modules/remote_db_init)
  webapp_userdata = {
    for region in local.all_regions : region =>
    base64gzip(templatefile("${local.userdata_dir}/${var.webapp_userdata_file}", merge(var.userdata_template_vars, local.otel_webapp_template_vars, {
      ADDITIONAL_WEBAPP_INSTALL_ARGS = var.webapp_additional_install_arguments
      CUSTOMER_ENV                   = var.kasm_domain_name
      CUSTOMER_NAME                  = local.standard_customer_name
      DB_ADDRESS                     = var.use_rds ? "database-${local.manager_db_target_resolved[region]}.${local.private_domain}" : local.db_private_hostname
      DEPLOYMENT_DOMAIN              = var.kasm_domain_name
      DEPLOYMENT_TYPE                = var.deployment_type
      IMAGE_TYPE                     = var.image_type
      DOCKER_LOGIN                   = tostring(var.docker_login)
      SM_REGION                      = var.primary_region
      SM_SYSTEM_CRED_ID              = local.sm_system_cred_arn
      KASM_DOWNLOAD_URL              = var.kasm_download_url
      KASM_STIG_OVERRIDE             = var.kasm_stig_url
      KASM_VERSION                   = var.kasm_version
      KASM_ZONE_NAME                 = local.region_kasm_zone_names[region]
      PROJECT_NAME                   = local.standard_customer_name
    })))
  }

  ## Userdata per Local Zone and per extra zone (local.sub_zone_keys). Mirrors the regional
  ## userdata, but KASM_ZONE_NAME comes from local.sub_zone_kasm_names and DB_ADDRESS
  ## resolves through manager_db_target_resolved (which falls through the zone's
  ## parent region to a cluster).
  local_zones_cpx_userdata = {
    for lz in local.sub_zone_keys : lz =>
    base64encode(templatefile("${local.userdata_dir}/${var.cpx_userdata_file}", merge(var.userdata_template_vars, local.otel_remote_template_vars[lz], {
      ADDITIONAL_CPX_INSTALL_ARGS = var.cpx_additional_install_arguments
      CUSTOMER_ENV                = var.kasm_domain_name
      CUSTOMER_NAME               = local.standard_customer_name
      DEPLOYMENT_DOMAIN           = var.kasm_domain_name
      DEPLOYMENT_TYPE             = var.deployment_type
      IMAGE_TYPE                  = var.image_type
      DOCKER_LOGIN                = tostring(var.docker_login)
      KASM_DOWNLOAD_URL           = var.kasm_download_url
      SM_REGION                   = var.primary_region
      SM_SYSTEM_CRED_ID           = local.sm_system_cred_arn
      KASM_STIG_OVERRIDE          = var.kasm_stig_url
      KASM_VERSION                = var.kasm_version
      KASM_ZONE_NAME              = local.sub_zone_kasm_names[lz]
      PRIVATE_LB_HOSTNAME         = "${lz}.${local.private_domain}"
      PROJECT_NAME                = local.standard_customer_name
    })))
  }

  local_zones_webapp_userdata = {
    for lz in local.sub_zone_keys : lz =>
    base64gzip(templatefile("${local.userdata_dir}/${var.webapp_userdata_file}", merge(var.userdata_template_vars, local.otel_webapp_template_vars, {
      ADDITIONAL_WEBAPP_INSTALL_ARGS = var.webapp_additional_install_arguments
      CUSTOMER_ENV                   = var.kasm_domain_name
      CUSTOMER_NAME                  = local.standard_customer_name
      DB_ADDRESS                     = var.use_rds ? "database-${local.manager_db_target_resolved[lz]}.${local.private_domain}" : local.db_private_hostname
      DEPLOYMENT_DOMAIN              = var.kasm_domain_name
      DEPLOYMENT_TYPE                = var.deployment_type
      IMAGE_TYPE                     = var.image_type
      DOCKER_LOGIN                   = tostring(var.docker_login)
      SM_REGION                      = var.primary_region
      SM_SYSTEM_CRED_ID              = local.sm_system_cred_arn
      KASM_DOWNLOAD_URL              = var.kasm_download_url
      KASM_STIG_OVERRIDE             = var.kasm_stig_url
      KASM_VERSION                   = var.kasm_version
      KASM_ZONE_NAME                 = local.sub_zone_kasm_names[lz]
      PROJECT_NAME                   = local.standard_customer_name
    })))
  }
}
