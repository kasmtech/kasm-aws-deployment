#########################################################################################
##                                                                                     ##
##  Kasm 1.20 dedicated ClickHouse node (install.sh role "clickhouse"), optional.      ##
##  The webapps' central OTel collector stores telemetry in it and the Kasm UI reads   ##
##  reports and logs from it. Without it the webapps install with --no-clickhouse.     ##
##                                                                                     ##
#########################################################################################

locals {
  clickhouse_private_hostname = "clickhouse.${local.private_domain}"
  clickhouse_user             = "kasm_otel"    # install.sh default writer (collector) user
  clickhouse_reader_user      = "kasm_otel_ro" # install.sh default read-only (Kasm UI) user
  clickhouse_database         = "kasm_otel"    # install.sh default database

  ## ClickHouse values for the webapp boot script; empty when the node is not deployed
  clickhouse_webapp_template_vars = {
    CLICKHOUSE_ENABLED     = tostring(var.deploy_clickhouse)
    CLICKHOUSE_ADDRESS     = var.deploy_clickhouse ? local.clickhouse_private_hostname : ""
    CLICKHOUSE_USER        = var.deploy_clickhouse ? local.clickhouse_user : ""
    CLICKHOUSE_READER_USER = var.deploy_clickhouse ? local.clickhouse_reader_user : ""
    CLICKHOUSE_DATABASE    = var.deploy_clickhouse ? local.clickhouse_database : ""
  }

  clickhouse_userdata = var.deploy_clickhouse ? base64gzip(
    templatefile("${local.userdata_dir}/${var.clickhouse_userdata_file}", merge(var.userdata_template_vars, {
      ADDITIONAL_CLICKHOUSE_INSTALL_ARGS = var.clickhouse_additional_install_arguments
      BLOCK_VOLUME_ID                    = aws_ebs_volume.clickhouse[0].id
      CLICKHOUSE_DATABASE                = local.clickhouse_database
      CLICKHOUSE_READER_USER             = local.clickhouse_reader_user
      CLICKHOUSE_USER                    = local.clickhouse_user
      CUSTOMER_ENV                       = var.kasm_domain_name
      CUSTOMER_NAME                      = local.standard_customer_name
      DEPLOYMENT_TYPE                    = var.deployment_type
      DOCKER_LOGIN                       = tostring(var.docker_login)
      IMAGE_TYPE                         = var.image_type
      KASM_DOWNLOAD_URL                  = var.kasm_download_url
      KASM_STIG_OVERRIDE                 = var.kasm_stig_url
      KASM_VERSION                       = var.kasm_version
      SM_REGION                          = var.primary_region
      SM_SYSTEM_CRED_ID                  = local.sm_system_cred_arn
    }))
  ) : ""

  ## Only the webapps talk to ClickHouse: the central collector writes over TLS native 9440
  ## and kasm_api reads over HTTPS 8443. Webapps placed in another region arrive over VPC
  ## peering, where security group references do not work, so those are allowed by VPC CIDR.
  clickhouse_sg_rules = {
    sgid                  = lookup(module.vpc[var.primary_region].security_group_ids, "clickhouse-security-group", null)
    sg_name               = "clickhouse-security-group"
    enable_default_egress = true
    rules = concat(
      flatten([
        for port in [8443, 9440] : concat(
          [
            for sg in concat([for region in local.all_regions : "${region}-webapp-security-group"], ["webapp-security-group"]) : {
              key         = "clickhouse-${port}-from-${sg}"
              description = "ClickHouse TLS ingress from Webapps"
              type        = "ingress"
              protocol    = "tcp"
              from_port   = port
              to_port     = port
              source_sgid = module.vpc[var.primary_region].security_group_ids[sg]
            }
          ],
          [
            for region in setsubtract(local.webapp_placement_regions, [var.primary_region]) : {
              key         = "clickhouse-${port}-from-${region}-vpc"
              description = "ClickHouse TLS ingress from Webapps in ${region}"
              type        = "ingress"
              protocol    = "tcp"
              from_port   = port
              to_port     = port
              cidr_blocks = [local.vpc_cidr[region]]
            }
          ]
        )
      ]),
      [
        {
          key         = "ssh-from-bastion"
          description = "ClickHouse SSH ingress from Bastion Host"
          type        = "ingress"
          protocol    = "tcp"
          from_port   = 22
          to_port     = 22
          source_sgid = module.vpc[var.primary_region].security_group_ids["bastion-security-group"]
        }
      ]
    )
  }
}

## Data volume, mounted at /opt/kasm by the boot script the same way as the database's
resource "aws_ebs_volume" "clickhouse" {
  count = var.deploy_clickhouse ? 1 : 0

  availability_zone = local.availability_zones[var.primary_region][0]
  encrypted         = true
  size              = var.clickhouse_block_volume_size
  type              = "gp3"

  tags = merge({ Name = "clickhouse-block-device" }, local.volume_backup_tags)

  provider = aws.regions[var.primary_region]
}

module "clickhouse_instance" {
  source = "./modules/instance"
  count  = var.deploy_clickhouse ? 1 : 0

  ami_id                = local.ami_ids[var.primary_region][local.tier_architecture["clickhouse"]]
  block_device_id       = aws_ebs_volume.clickhouse[0].id
  instance_profile_name = module.kasminit_role.instance_profile_name
  instance_type         = var.clickhouse_instance_type
  kasm_role             = "clickhouse"
  name                  = "${local.standard_customer_name}-clickhouse"
  security_group_ids    = [module.vpc[var.primary_region].security_group_ids["clickhouse-security-group"]]
  ssh_key_name          = local.mgmt_ssh_key_name
  subnet_id             = local.database_subnet_id
  user_data             = local.clickhouse_userdata

  providers = {
    aws = aws.regions[var.primary_region]
  }
}

resource "aws_route53_record" "clickhouse" {
  count = var.deploy_clickhouse ? 1 : 0

  zone_id = aws_route53_zone.private_zone.zone_id
  name    = local.clickhouse_private_hostname
  type    = "A"
  ttl     = 60
  records = [module.clickhouse_instance[0].private_ip]

  provider = aws.regions[var.primary_region]
}
