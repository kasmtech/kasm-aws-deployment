#######################################
##                                   ##
##    AWS Authentication Variables   ##
##                                   ##
#######################################

variable "aws_profile" {
  description = "The AWS CLI profile used to authenticate against AWS"
  type        = string
  default     = "default"
}

variable "dns_aws_profile" {
  description = "The AWS CLI profile used to manage the parent DNS zone (may differ from aws_profile when the parent zone lives in another account)"
  type        = string
  default     = "default"
}

variable "dns_aws_region" {
  description = "The AWS region to use to be used to authenticate against AWS with."
  type        = string
  default     = "us-east-1"
}

variable "backend_bucket" {
  description = "The name of the backend bucket that contains the state file"
  type        = string
}

variable "backend_bucket_region" {
  description = "The AWS region of the backend bucket that contains the state file"
  type        = string
  default     = "us-east-2"

  validation {
    condition     = can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]$", var.backend_bucket_region))
    error_message = "backend_bucket_region must be a valid AWS region name, e.g. us-east-2."
  }
}

#######################################
##                                   ##
##   Customer Deployment Variables   ##
##                                   ##
#######################################

variable "customer_name" {
  description = "The full name of the new Kasm Customer"
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9._ -]{1,256}$", var.customer_name))
    error_message = "The customer_name variable can only consist of a maximum of 256 characters including letters, numbers, dash (-), underscore (_), period (.), and space ( )."
  }
}

variable "deployment_type" {
  description = "Type of Kasm deployment"
  type        = string
  default     = "Multi-Region"

  validation {
    condition     = contains(["Multi-Cloud", "Multi-Region", "Multi-Server", "Single-Server"], var.deployment_type)
    error_message = "The deployment_type variable can only be one of Multi-Cloud, Multi-Region, Multi-Server, or Single-Server."
  }
}

variable "primary_region" {
  description = "The primary region you want to deploy Kasm into"
  type        = string

  validation {
    condition     = can(regex("^([a-z]{2}-[a-z]{4,}-[\\d]{1})$", var.primary_region))
    error_message = "The aws_region must be a valid Amazon Web Services (AWS) Region name, e.g. us-east-1"
  }
}

variable "secondary_regions" {
  description = "Extra AWS regions where you want to depoy Kasm to"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for region in var.secondary_regions : can(regex("^([a-z]{2}-[a-z]{4,}-[\\d]{1})$", region))])
    error_message = "The aws_region must be a valid Amazon Web Services (AWS) Region name, e.g. us-east-1"
  }
}

variable "zones_per_region" {
  description = "Kasm zones per region, keyed by region; unlisted regions get one zone"
  type        = map(number)
  default     = {}

  validation {
    condition     = alltrue([for zones in values(var.zones_per_region) : zones >= 1 && floor(zones) == zones])
    error_message = "zones_per_region values must be whole numbers of 1 or more."
  }
}

variable "windows_excluded_regions" {
  description = "Subset of regions where Windows Autoscale Config should be skipped. Use for newer AWS regions where Amazon (owner 801119661308) has not yet published Windows Server AMIs (e.g. ap-east-2, mx-central-1)."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for region in var.windows_excluded_regions : can(regex("^([a-z]{2}-[a-z]{4,}-[\\d]{1})$", region))])
    error_message = "Each entry in windows_excluded_regions must be a valid AWS region name, e.g. ap-east-2"
  }
}

variable "compute_excluded_regions" {
  description = "Subset of regions where only base networking (VPC, subnets) and security groups are deployed. Public/private ALBs, WAF, the kasm_zone module (webapp/cpx/proxy ASGs), per-region ACM certs, and per-region public DNS records are skipped. Use when an AWS region is in a degraded state (e.g. ALB creation failing in me-central-1) and you want to keep the VPC plumbing in place while skipping compute-tier resources. The primary_region cannot appear in this list."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for region in var.compute_excluded_regions : can(regex("^([a-z]{2}-[a-z]{4,}-[\\d]{1})$", region))])
    error_message = "Each entry in compute_excluded_regions must be a valid AWS region name, e.g. me-central-1"
  }

  validation {
    condition     = !contains(var.compute_excluded_regions, var.primary_region)
    error_message = "primary_region cannot appear in compute_excluded_regions — the primary region hosts the private LB, primary webapp, and DB and is required for any deployment."
  }
}

#######################################
##                                   ##
##         AWS DNS Variables         ##
##                                   ##
#######################################

variable "create_route53_zone" {
  description = "Whether or not to create a public route53 zone"
  type        = bool
  default     = true
}

variable "route53_query_logging_enabled" {
  description = "Send DNS query logs for the Kasm public zone to CloudWatch Logs (only when create_route53_zone = true)"
  type        = bool
  default     = true
}

variable "route53_query_log_retention_days" {
  description = "Days to keep the DNS query logs (0 = never expire)"
  type        = number
  default     = 7

  validation {
    condition     = contains([0, 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.route53_query_log_retention_days)
    error_message = "route53_query_log_retention_days must be a retention period CloudWatch Logs supports."
  }
}

variable "create_route53_query_log_resource_policy" {
  description = "Create the CloudWatch Logs resource policy that lets Route53 write query logs; set false when the DNS account already has one covering /aws/route53/*"
  type        = bool
  default     = true
}

variable "parent_dns_zone_name" {
  description = "The Parent (or root) domain name to use for your Kasm deployment - used when adding DNS zone NS records to the Parent zone"
  type        = string
  default     = ""

  validation {
    condition     = var.parent_dns_zone_name == "" ? true : can(regex("^[a-z0-9]+([\\-\\.]{1}[a-z0-9]+)*\\.[a-z]{2,6}", var.parent_dns_zone_name))
    error_message = "There are invalid characters in the parent_dns_zone_name - it must be a valid domain name."
  }
}

variable "kasm_domain_name" {
  description = "The domain name to use for your Kasm deployment - used when creating a new DNS zone"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+([\\-\\.]{1}[a-z0-9]+)*\\.[a-z]{2,6}", var.kasm_domain_name))
    error_message = "There are invalid characters in the kasm_domain_name - it must be a valid domain name."
  }
}

#######################################
##                                   ##
##         Kasm VPC Variables        ##
##                                   ##
#######################################

variable "vpc_name" {
  description = "The display name to use for the Management VPC"
  type        = string
  default     = null
}

variable "base_vpc_cidr" {
  description = "Top level CIDR to use for Management VPC"
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrsubnet(var.base_vpc_cidr, 0, 0))
    error_message = "The management_vpc_cidr variable must be a valid IPv4 subnet in CIDR notation; e.g., 10.0.0.0/16."
  }
}

variable "number_of_availability_zones" {
  description = "Number of availability zones to create subnets in for autoscaled and load balancer subnets to ensure availability and redudency within the VPC or region."
  type        = number
}

variable "availability_zone_exclusions" {
  description = "Map of region to list of AZ names or zone IDs to exclude from subnet creation. Use when AWS reports an AZ as 'available' but rejects new subnet creation due to capacity or account restrictions (e.g. {\"me-central-1\" = [\"mec1-az2\"]})."
  type        = map(list(string))
  default     = {}
}

variable "single_nat_gateway" {
  description = "Should be true if you want to provision a single shared NAT Gateway across all of your private networks"
  type        = bool
  default     = false
}

#######################################
##                                   ##
##         Security Variables        ##
##                                   ##
#######################################

variable "mgmt_ssh_key" {
  description = "The managment SSH Key name"
  type        = string
  default     = "mgmt"
}

variable "ssh_key" {
  description = "The name of SSH key to attach to the instances"
  type        = string
  default     = "mgmt"
}

variable "public_ssh_ingress_ips" {
  description = "CIDRs allowed to SSH to the bastion host"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for subnet in var.public_ssh_ingress_ips : can(cidrhost(subnet, 0))])
    error_message = "The public_ssh_ingress_ips must be a list of valid CIDRs."
  }
}

variable "deploy_bastion" {
  description = "Deploy a bastion host in the primary region"
  type        = bool
  default     = false
}

variable "bastion_instance_type" {
  description = "Bastion instance type"
  type        = string
  default     = "t3.medium"
}

variable "public_web_access_ips" {
  description = "List of Public IP addresses in CIDR notation to allow access to this Kasm deployment. Default value is [0.0.0.0/0], but can be set to a client's public addresses to restrict access to Kasm by specific addresses."
  type        = list(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = alltrue([for subnet in var.public_web_access_ips : can(cidrhost(subnet, 0))])
    error_message = "One of the public_web_access_ips values in invalid. This variable should be a list of valid Subnet CIDRs. Default is [0.0.0.0/0]."
  }
}

#######################################
##                                   ##
##      Load Balancer Variables      ##
##                                   ##
#######################################

variable "lb_zone_config_file" {
  description = "The filepath to the file containing the Kasm Zone configuration details"
  type        = string
  default     = "lb_zone_config.json"
}

variable "public_lb_ssl_policy" {
  description = "TLS security policy of every ALB HTTPS listener, public and private"
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-3-PQ-2025-09"

  validation {
    condition     = can(regex("^ELBSecurityPolicy-", var.public_lb_ssl_policy))
    error_message = "public_lb_ssl_policy must be an AWS ELB security policy name (ELBSecurityPolicy-*)."
  }
}

variable "certificate_key_algorithm" {
  description = "Key algorithm of the ACM certificates the module requests. ECDSA P-384 by default; a deployed certificate keeps its key until it is replaced"
  type        = string
  default     = "EC_secp384r1"

  validation {
    condition     = contains(["RSA_2048", "EC_prime256v1", "EC_secp384r1"], var.certificate_key_algorithm)
    error_message = "certificate_key_algorithm must be one ACM can issue: RSA_2048, EC_prime256v1 or EC_secp384r1."
  }
}

variable "certificate_arns" {
  description = "Existing ACM certificate ARNs keyed by region; regions not listed get a new certificate"
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for arn in values(var.certificate_arns) : can(regex("^arn:aws[a-z-]*:acm:", arn))])
    error_message = "certificate_arns values must be ACM certificate ARNs."
  }
}

variable "http_redirect_rule_action" {
  description = "Public Load Balancer HTTP redirect rule action"
  type = object({
    type        = string
    status_code = string
    protocol    = string
  })
  default = {
    type        = "redirect"
    status_code = "HTTP_301"
    protocol    = "HTTPS"
  }
}

variable "http_listener_redirect" {
  description = "Public Load Balancer HTTP redirect settings"
  type = object({
    port        = number
    protocol    = string
    action_type = string
    redirect = object({
      port        = number
      protocol    = string
      status_code = string
    })
  })
  default = {
    port        = 80
    protocol    = "HTTP"
    action_type = "redirect"
    redirect = {
      port        = 443
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

variable "proxy_health_check" {
  description = "Kasm Proxy-only Load Balancer healthcheck"
  type = object({
    enabled             = bool
    path                = string
    matcher             = number
    protocol            = string
    timeout_in_sec      = number
    interval_in_sec     = number
    healthy_threshold   = number
    unhealthy_threshold = number
    port                = number
  })
  default = {
    enabled             = true
    path                = "/desktop"
    matcher             = 301
    protocol            = "HTTPS"
    timeout_in_sec      = 10
    interval_in_sec     = 30
    healthy_threshold   = 3
    port                = 443
    unhealthy_threshold = 3
  }
}

variable "instance_health_check_grace_period" {
  description = "Seconds the webapp, CPX and proxy autoscaling groups wait after launch before ELB health checks can mark an instance unhealthy. Must cover the full userdata bootstrap (Kasm install, hardening, OS update) plus the target group's healthy threshold, or new instances are replaced before they finish booting."
  type        = number
  default     = 900

  validation {
    condition     = var.instance_health_check_grace_period >= 300
    error_message = "The instance_health_check_grace_period must be at least 300 seconds."
  }
}

variable "webapp_health_check" {
  description = "Kasm API Webapp Load Balancer healthcheck"
  type = object({
    enabled             = bool
    path                = string
    matcher             = number
    protocol            = string
    timeout_in_sec      = number
    interval_in_sec     = number
    healthy_threshold   = number
    unhealthy_threshold = number
    port                = number
  })
  default = {
    enabled             = true
    path                = "/api/__healthcheck"
    matcher             = 200
    protocol            = "HTTPS"
    timeout_in_sec      = 10
    interval_in_sec     = 30
    healthy_threshold   = 3
    port                = 443
    unhealthy_threshold = 3
  }
}

#######################################
##                                   ##
##   Optional Deployment Variables   ##
##                                   ##
#######################################

variable "freeform_tags" {
  description = "Additional tags to add to Terraform-deployed Kasm services (beyond those in locals.tf file)"
  type        = map(any)
  default     = null
}

variable "managed_by" {
  description = "Value of the Managed_by tag applied to all AWS resources (e.g. the tool or wrapper that drives this module)"
  type        = string
  default     = "opentofu"

  validation {
    condition     = can(regex("^[\\w .:/=+@-]{1,256}$", var.managed_by))
    error_message = "The managed_by variable must be 1-256 characters of letters, numbers, spaces, or _ . : / = + - @ (AWS tag value rules)."
  }
}

variable "generate_db_preseed" {
  description = "Seed the Kasm database with admin groups and users, API accounts, zones and agent autoscale configs, merged over the seed in the Kasm release"
  type        = bool
  default     = true
}

variable "upload_db_preseed" {
  description = "Upload the DB preseed overrides and merge script to db_backup_bucket_name (under aws/<customer>/), where the DB reads them at first boot. Disable only when a wrapper uploads them instead."
  type        = bool
  default     = true
}

variable "db_preseed_kms_key_arn" {
  description = "KMS key that encrypts the uploaded DB preseed objects (SSE-KMS); null uses the account's aws/s3 key"
  type        = string
  default     = null
}

variable "disable_db_logging" {
  description = "Set the log_retention global setting to 0 in the DB preseed"
  type        = bool
  default     = false
}

variable "generate_passwords" {
  description = "Generate any Kasm password or token whose kasm_* input is left empty. Set false only when every credential is supplied."
  type        = bool
  default     = true
}

variable "deploy_nfs" {
  description = "Whether or not to deploy NFS services"
  type        = bool
  default     = false
}

variable "nfs_profile_path" {
  description = "The NFS export mount path for persistent profiles"
  type        = string
  default     = "/kasm/profiles"
}

variable "s3_persistent_profiles" {
  description = "Used to create VPC endpoints for private S3 access by resources"
  type        = bool
  default     = false
}

variable "s3_storage_provider" {
  description = "Used to create an AWS IAM user/group/policy for S3 bucket access with Storage Provider"
  type        = bool
  default     = false
}

variable "db_backup_bucket_name" {
  description = "Name of an existing S3 bucket for automated Kasm DB backups (and the rendered DB preseed when generate_db_preseed = true). The module grants the DB role access to it but does not create it."
  type        = string
}

variable "db_backup_bucket_region" {
  description = "Region of db_backup_bucket_name. Required; there is no default."
  type        = string

  validation {
    condition     = can(regex("^([a-z]{2}-[a-z]{4,}-[\\d]{1})$", var.db_backup_bucket_region))
    error_message = "The db_backup_bucket_region must be a valid Amazon Web Services (AWS) Region name, e.g. us-east-1"
  }
}

variable "s3_profile_bucket_base_name" {
  description = "AWS S3 Persistent Profile user name"
  type        = string
  default     = ""

  validation {
    condition     = var.s3_profile_bucket_base_name == "" ? true : can(regex("^[a-zA-Z-0-9-]{1,50}", var.s3_profile_bucket_base_name))
    error_message = "Variable s3_profile_policy_name_prefix must be unique across the AWS account, and can only consist of a maximum of 50 characters including letters, numbers, or dash (-)."
  }
}

variable "aws_s3_persistent_profile_policy_name" {
  description = "AWS S3 Persistent Profile policy name"
  type        = string
  default     = ""

  validation {
    condition     = var.aws_s3_persistent_profile_policy_name == "" ? true : can(regex("^[a-zA-Z-0-9-=.@,]{1,50}", var.aws_s3_persistent_profile_policy_name))
    error_message = "The aws_s3_persistent_profile_policy_name variable must be unique across the AWS account, and can only consist of a maximum of 50 characters including letters, numbers, dash (-), period (.), equal (=), comma (,), or at (@)."
  }
}

variable "s3_storage_provider_bucket_base_name" {
  description = "AWS S3 Storage Provider Bucket Base name"
  type        = string
  default     = ""

  validation {
    condition     = var.s3_storage_provider_bucket_base_name == "" ? true : can(regex("^[a-zA-Z-0-9-]{1,50}", var.s3_storage_provider_bucket_base_name))
    error_message = "Variable s3_storage_provider_bucket_base_name must be unique across the AWS account, and can only consist of a maximum of 50 characters including letters, numbers, or dash (-)."
  }
}

variable "aws_s3_storage_provider_policy_name" {
  description = "AWS S3 Persistent Profile policy name"
  type        = string
  default     = ""

  validation {
    condition     = var.aws_s3_storage_provider_policy_name == "" ? true : can(regex("^[a-zA-Z-0-9-=.@,]{1,50}", var.aws_s3_storage_provider_policy_name))
    error_message = "The aws_s3_storage_provider_policy_name variable must be unique across the AWS account, and can only consist of a maximum of 50 characters including letters, numbers, dash (-), period (.), equal (=), comma (,), or at (@)."
  }
}

variable "enable_s3_logging" {
  description = "Whether or not to enable S3 logging"
  type        = bool
  default     = false
}

variable "use_rds" {
  description = "Whether or not to use RDS (Aurora) for the database in place of the VM-based DB"
  type        = bool
  default     = false
}

variable "aws_sm_recovery_window_in_days" {
  description = "Recovery window (in days) applied to every AWS Secrets Manager secret managed by this repo. Use 0 only for tear-down workflows that destroy + reapply inside the window."
  type        = number
  default     = 7

  validation {
    condition     = var.aws_sm_recovery_window_in_days == 0 || (var.aws_sm_recovery_window_in_days >= 7 && var.aws_sm_recovery_window_in_days <= 30)
    error_message = "aws_sm_recovery_window_in_days must be 0 (immediate delete) or between 7 and 30 (AWS-allowed range)."
  }
}

#######################################
##                                   ##
##           RDS Variables           ##
##                                   ##
#######################################

variable "rds_dr_regions" {
  description = "Subset of secondary_regions in which to deploy Aurora Global Database secondary (read-only) clusters. Empty list = no DR clusters; only the primary writer in primary_region. Each entry must also be in secondary_regions."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for region in var.rds_dr_regions : can(regex("^([a-z]{2}-[a-z]{4,}-[\\d]{1})$", region))])
    error_message = "Each entry in rds_dr_regions must be a valid AWS Region name, e.g. us-west-2."
  }

  validation {
    condition     = length(var.rds_dr_regions) == length(distinct(var.rds_dr_regions))
    error_message = "rds_dr_regions must not contain duplicates."
  }

  validation {
    condition     = alltrue([for region in var.rds_dr_regions : contains(var.secondary_regions, region)])
    error_message = "Every rds_dr_regions entry must also appear in secondary_regions, since the regional VPC and subnet group only exist in regions listed there."
  }

  validation {
    condition     = !contains(var.rds_dr_regions, var.primary_region)
    error_message = "primary_region cannot appear in rds_dr_regions — the primary region is the Aurora writer, not a DR target."
  }
}

variable "rds_engine" {
  description = "Aurora engine. Valid values: aurora-mysql, aurora-postgresql."
  type        = string
  default     = "aurora-postgresql"

  validation {
    condition     = contains(["aurora-mysql", "aurora-postgresql"], var.rds_engine)
    error_message = "rds_engine must be aurora-mysql or aurora-postgresql."
  }
}

variable "rds_engine_version" {
  description = "Aurora engine version. Must be a globally-supported Aurora version."
  type        = string
  default     = "15.4"
}

variable "rds_database_name" {
  description = "Initial database name created on cluster bootstrap. Set to empty string to skip creating an initial database."
  type        = string
  default     = "kasm"
}

variable "rds_master_username" {
  description = "Master (admin) username for the Aurora cluster"
  type        = string
  default     = "kasmadmin"
}

variable "rds_instance_class" {
  description = "Instance class for cluster instances"
  type        = string
  default     = "db.r6g.large"
}

variable "rds_instances" {
  description = "Map of cluster instances to create in each regional cluster. Defaults to one writer (per cluster, the writer for the primary cluster, readers for the rest)."
  type        = any
  default = {
    one = {}
  }
}

variable "rds_backup_retention_period" {
  description = "Days to retain Aurora automated backups"
  type        = number
  default     = 7
}

variable "rds_deletion_protection" {
  description = "Whether to enable deletion protection on Aurora clusters"
  type        = bool
  default     = true
}

variable "rds_skip_final_snapshot" {
  description = "Whether to skip the final snapshot when destroying Aurora clusters"
  type        = bool
  default     = false
}

variable "rds_serverlessv2_scaling_configuration" {
  description = "Aurora Serverless v2 ACU bounds. Leave empty to use provisioned (non-serverless) instances. When set, must contain min_capacity and max_capacity."
  type        = map(number)
  default     = {}
}

variable "rds_enable_write_forwarding" {
  description = "Enable write-forwarding on Aurora Global Database secondary clusters. When true, app traffic against a secondary cluster endpoint writes by transparently forwarding to the global writer. Requires var.use_rds = true."
  type        = bool
  default     = true
}

variable "rds_failover_enabled" {
  description = "Deploy the automated cross-region failover Lambda for the Aurora Global Database. When false, failover is operator-only via the documented runbook. Requires var.use_rds = true and at least one entry in var.rds_dr_regions."
  type        = bool
  default     = true
}

variable "rds_failover_allow_data_loss" {
  description = "Whether the failover Lambda is permitted to call failover-global-cluster with AllowDataLoss=true. Set false for managed planned failovers only (requires healthy primary)."
  type        = bool
  default     = true
}

variable "rds_failover_alarm_evaluation_periods" {
  description = "Number of consecutive alarm periods the primary cluster must be unreachable before failover is triggered. Higher values reduce flapping but increase RTO."
  type        = number
  default     = 3

  validation {
    condition     = var.rds_failover_alarm_evaluation_periods >= 1 && var.rds_failover_alarm_evaluation_periods <= 10
    error_message = "rds_failover_alarm_evaluation_periods must be between 1 and 10."
  }
}

variable "rds_failover_alarm_period_seconds" {
  description = "CloudWatch alarm period in seconds. Combined with evaluation_periods determines effective detection window (default: 3 * 60 = 180s)."
  type        = number
  default     = 60

  validation {
    condition     = contains([10, 30, 60, 300], var.rds_failover_alarm_period_seconds)
    error_message = "rds_failover_alarm_period_seconds must be one of 10, 30, 60, or 300 (CloudWatch standard periods)."
  }
}

variable "rds_failover_sns_subscribers" {
  description = "Email addresses to subscribe to failover SNS notifications. Empty list = no email subscribers (topic still exists for external wiring)."
  type        = list(string)
  default     = []
}

variable "manager_db_target" {
  description = "Map from manager/webapp region to the RDS cluster region that group's writes should target. Defaults to region-affinity (manager region = cluster region) when a region is omitted; manager regions with no local cluster fall back to var.primary_region. Each value must be either var.primary_region or an entry in var.rds_dr_regions."
  type        = map(string)
  default     = {}

  validation {
    condition = alltrue([
      for k, v in var.manager_db_target : contains(concat([var.primary_region], var.rds_dr_regions), v)
    ])
    error_message = "Each manager_db_target value must equal var.primary_region or appear in var.rds_dr_regions."
  }
}

variable "run_remote_db_init" {
  description = "Operator gate for the one-shot Aurora preseed job. Set to true on the first apply that creates the RDS cluster; flip back to false immediately after success. Requires var.use_rds = true."
  type        = bool
  default     = false
}

variable "run_remote_db_upgrade" {
  description = "Operator gate for the one-shot Aurora upgrade job. Set to true (with run_remote_db_init = false) after bumping kasm_version / kasm_download_url to the target release; flip back to false once the SSM status parameter reads 'upgraded:<version>:...'. The ephemeral host backs up the database (local + S3), runs the new release's init_remote_db role, restores the backup, then runs db_upgrade. Requires var.use_rds = true. Mutually exclusive with run_remote_db_init."
  type        = bool
  default     = false
}

variable "db_schema_upgrade" {
  description = "VM database only (use_rds = false): run the Kasm database schema upgrade (db-post.sh -u) when the DB instance's userdata runs. Set to true for the apply that rebuilds the DB on a newer kasm_version; the RDS equivalent is run_remote_db_upgrade."
  type        = bool
  default     = false
}

variable "force_remote_db_init" {
  description = "Whether or not to force the DB to initilize. In upgrade mode, forces the upgrade even if kasm_init_marker already records the target release."
  type        = bool
  default     = false
}

variable "remote_db_init_instance_type" {
  description = "EC2 instance type for the ephemeral Aurora init host. The init job is short-lived (under 15 min); the default is sufficient. Override only when the Kasm installer footprint outgrows it."
  type        = string
  default     = "t3.small"

  validation {
    condition     = can(regex("^[a-z0-9]+\\.[a-z0-9]+$", var.remote_db_init_instance_type))
    error_message = "remote_db_init_instance_type must be a valid EC2 instance type (e.g. t3.small, m6i.large)."
  }
}

variable "remote_db_init_root_volume_size" {
  description = "Root EBS volume size in GiB for the ephemeral Aurora init/upgrade host. Upgrade mode stages a full pg_dump of the Kasm database on local disk before uploading it to S3, so size this above the largest expected backup. 50 GiB covers most deployments; raise it for large session/log histories."
  type        = number
  default     = 50

  validation {
    condition     = var.remote_db_init_root_volume_size >= 8 && var.remote_db_init_root_volume_size <= 16384
    error_message = "remote_db_init_root_volume_size must be between 8 and 16384 GiB (EBS gp3 limits; 8 GiB is the minimum for the Ubuntu AMI)."
  }
}

variable "remote_db_init_ami_id" {
  description = "Optional override AMI ID for the ephemeral Aurora init host. Empty string = fall back to data.aws_ami.instance[var.primary_region] (same image as the rest of the deployment)."
  type        = string
  default     = ""

  validation {
    condition     = var.remote_db_init_ami_id == "" || can(regex("^ami-[a-f0-9]{8,17}$", var.remote_db_init_ami_id))
    error_message = "remote_db_init_ami_id must be empty or a valid AMI ID (e.g. ami-0123456789abcdef0)."
  }
}

variable "webapp_deployment_target" {
  description = "Per-zone webapp placement override. Maps zone-name (entries in primary_region + secondary_regions) to the AWS region where that zone's webapp ASG should physically deploy. Zones omitted from this map default to var.primary_region (today's centralized behavior). Used to co-locate a zone's webapps with its local Aurora secondary cluster (low-latency reads, writes forward to the global writer). Example: { eu-central-1 = eu-central-1 } places eu-central webapps in eu-central, leaving us-west webapps in primary."
  type        = map(string)
  default     = {}

  validation {
    condition = alltrue([
      for placement in values(var.webapp_deployment_target) :
      contains(concat([var.primary_region], var.secondary_regions), placement)
    ])
    error_message = "Every value in webapp_deployment_target must be either var.primary_region or one of var.secondary_regions. Placement regions must have a VPC available."
  }

  validation {
    condition = var.use_rds || alltrue([
      for placement in values(var.webapp_deployment_target) :
      placement == var.primary_region
    ])
    error_message = "Non-primary entries in webapp_deployment_target require use_rds = true. With the VM-based DB the only database lives in primary_region, so placing webapps elsewhere just adds LB cost and DRG traffic with no latency benefit. Either set use_rds = true (and provision a secondary Aurora cluster via var.rds_dr_regions) or remove the non-primary placement."
  }
}

#######################################
##                                   ##
##         Pre-Set Variables         ##
##                                   ##
#######################################

variable "aws_to_kasm_zone_map" {
  description = "Kasm zone name per region or Local Zone, where it is not aws-<name>"
  type        = map(string)
  default     = {}
}

#######################################
##                                   ##
##           Kasm Variables          ##
##                                   ##
#######################################

variable "kasm_download_url" {
  description = "The URL for the Kasm Workspaces build"
  type        = string
  # Module-specific default, locked to the release tag; override per deployment via tfvars.
  default = "https://kasm-static-content.s3.us-east-1.amazonaws.com/kasm_release_1.19.0-latest.tar.gz"
}

variable "kasm_stig_url" {
  description = "The override url to use to download Kasm stigs. Leave as blank to use the default url."
  type        = string
  default     = ""
}

variable "kasm_version" {
  description = "The version of Kasm to install"
  type        = string
  # Module-specific default, locked to the release tag; override per deployment via tfvars.
  default = "1.19.0"
}

variable "enable_kasm_otel" {
  description = "Wire the Kasm 1.20 OpenTelemetry collectors on every role; null = automatic for kasm_version 1.20.0 and later"
  type        = bool
  default     = null
}

variable "otel_forward_endpoint" {
  description = "Where the webapps' collector forwards telemetry: an OTLP/HTTP URL, \"local\" for an OTLP/HTTP receiver on the webapp itself (port 4318), or empty for none"
  type        = string
  default     = ""

  validation {
    condition     = var.otel_forward_endpoint == "" || var.otel_forward_endpoint == "local" || can(regex("^https?://[^\\s\"'<>]+$", var.otel_forward_endpoint))
    error_message = "otel_forward_endpoint must be empty, \"local\" or an http(s) URL."
  }
}

variable "otel_forward_token" {
  description = "Bearer token for otel_forward_endpoint"
  type        = string
  default     = ""
  sensitive   = true

  ## The Kasm installer refuses any other character
  validation {
    condition     = var.otel_forward_token == "" || can(regex("^[A-Za-z0-9][A-Za-z0-9_.-]*$", var.otel_forward_token))
    error_message = "otel_forward_token takes letters, numbers, '_', '.' and '-' only, starting with a letter or number."
  }
}

variable "kasm_otel_token" {
  description = "Bearer token the OTel collectors use to reach the webapps' collector. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_otel_token == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}$", var.kasm_otel_token))
    error_message = "The OTel token should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "kasm_otel_db_monitor_password" {
  description = "Password of the kasm_otel_monitor database role the collectors read PostgreSQL metrics with. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_otel_db_monitor_password == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}$", var.kasm_otel_db_monitor_password))
    error_message = "The OTel DB monitor password should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "deploy_clickhouse" {
  description = "Deploy the Kasm 1.20 dedicated ClickHouse node and store telemetry in it"
  type        = bool
  default     = false
}

variable "clickhouse_instance_type" {
  description = "The instance size for the ClickHouse instance"
  type        = string
  default     = "t3.2xlarge"
}

variable "clickhouse_block_volume_size" {
  description = "The size of the ClickHouse data volume in GBs"
  type        = number
  default     = 150
}

variable "clickhouse_additional_install_arguments" {
  description = "Additional arguments to send to the Kasm ClickHouse role for advanced installations"
  type        = string
  default     = ""
}

variable "kasm_clickhouse_password" {
  description = "Password of the ClickHouse writer user the OTel collector exports with. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_clickhouse_password == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}$", var.kasm_clickhouse_password))
    error_message = "The ClickHouse password should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "kasm_clickhouse_reader_password" {
  description = "Password of the read-only ClickHouse user the Kasm UI reads reports and logs with. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_clickhouse_reader_password == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}$", var.kasm_clickhouse_reader_password))
    error_message = "The ClickHouse reader password should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

##############################
##                          ##
## Kasm Password Variables  ##
##                          ##
##############################

variable "kasm_database_password" {
  description = "The password for the database. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_database_password == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}", var.kasm_database_password))
    error_message = "The Kasm Database should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "kasm_manager_token" {
  description = "The manager token value for Agents to authenticate to webapps. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_manager_token == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}", var.kasm_manager_token))
    error_message = "The Manager Token should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "kasm_service_token" {
  description = "The service registration token value for Guac RDP servers to authenticate to webapps. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_service_token == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}", var.kasm_service_token))
    error_message = "The Service Registration Token should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "kasm_admin_password" {
  description = "The administrative user password. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_admin_password == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}", var.kasm_admin_password))
    error_message = "The Kasm Admin should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "kasm_siteadmin_password" {
  description = "The siteadmin user password. No special characters"
  type        = string
  default     = ""
}

variable "kasm_system_password" {
  description = "The kasm system user password. No special characters"
  type        = string
  default     = ""
}

variable "kasm_user_password" {
  description = "The standard (non administrator) user password. No special characters"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.kasm_user_password == "" ? true : can(regex("^[a-zA-Z0-9]{12,40}", var.kasm_user_password))
    error_message = "The Kasm User should be a string between 12 and 40 letters or numbers with no special characters."
  }
}

variable "kasm_workspaceadmin_password" {
  description = "The workspaceadmin user password. No special characters"
  type        = string
  default     = ""
}

#######################################
##                                   ##
##         Compute Variables         ##
##                                   ##
#######################################

##############################
##                          ##
## Global Compute Variables ##
##                          ##
##############################

variable "image_type" {
  description = "DB Init base AMI type. Valid values are: ubuntu or al2."
  type        = string
  default     = "ubuntu"
}

variable "vm_instance_lookups" {
  description = "Per-image-type AMI lookup filters (owner account id + name regex, with a second regex for ARM instance types) for AWS AMI data sources."
  type = map(object({
    account_id      = string
    image_regex     = string
    arm_image_regex = optional(string)
  }))
  default = {
    ubuntu = {
      account_id      = "099720109477"
      image_regex     = "ubuntu-minimal/images/hvm-ssd.*/ubuntu-noble-24.04-amd64-minimal.*"
      arm_image_regex = "ubuntu-minimal/images/hvm-ssd.*/ubuntu-noble-24.04-arm64-minimal.*"
    }
    al2 = {
      account_id      = "amazon"
      image_regex     = "al2023-ami-2023.*-x86_64"
      arm_image_regex = "al2023-ami-2023.*-arm64"
    }
    windows = {
      account_id  = "801119661308"
      image_regex = "^Windows_Server-2025-English-Full-Base-"
    }
  }
}

##############################
##                          ##
##      Agent Variables     ##
##                          ##
##############################

variable "agent_instance_type" {
  description = "The instance type to use for agents"
  type        = string
  default     = "t3.large"
}

variable "agent_max_instances" {
  description = "Maximum number of agents Kasm launches per zone"
  type        = number
  default     = 10
}

variable "agent_volume_size" {
  description = "Root volume size in GB of the agents Kasm launches"
  type        = number
  default     = 150
}

variable "agent_cores_override" {
  description = "CPU cores Kasm counts per agent; null uses the instance type's vCPUs"
  type        = number
  default     = null
}

variable "agent_memory_override_gb" {
  description = "Memory in GB Kasm counts per agent; null uses the instance type's memory"
  type        = number
  default     = null
}

variable "agent_standby_cores" {
  description = "Spare CPU cores Kasm keeps ready in each zone"
  type        = number
  default     = 4
}

variable "agent_standby_memory_mb" {
  description = "Spare memory in MB Kasm keeps ready in each zone"
  type        = number
  default     = 8192
}

variable "agent_type" {
  description = "Subnet type Kasm launches agents into: public or private"
  type        = string
  default     = "public"

  validation {
    condition     = contains(["private", "public"], var.agent_type)
    error_message = "agent_type must be public or private."
  }
}

variable "agent_additional_install_arguments" {
  description = "Additional arguments to send to the Kasm agent for advanced installations"
  type        = string
  default     = "-O"

  validation {
    condition     = var.agent_additional_install_arguments == "" || can(regex("^[\\d\\w]*", var.agent_additional_install_arguments))
    error_message = "The agent_additional_install_arguments variable can only be valid Kasm arguments. Refer to the Kasm install documentation for additional details."
  }
}

## AWS Local Zones to opt into, keyed by parent region. Each Local Zone gets a
## public agent subnet (IGW-routed, like agent_public_subnets) and a Kasm
## Autoscale config row pointed at that subnet, so Kasm can launch agents into
## the Local Zone for users near it. Webapps/CPX/RDS/LBs remain in regular AZs.
##
## Local Zone names follow the form "<region>-<city>-<id><letter>", e.g.
## "us-east-1-bos-1a". The opt-in group name is derived by stripping the
## trailing letter ("us-east-1-bos-1"). Each key must be a region that appears
## in primary_region or secondary_regions; LZs in regions not present in this
## deployment are ignored.
variable "local_zones" {
  description = "Map of parent region to map of AWS Local Zone AZ name => CIDR slot index. Each LZ gets a public agent subnet at cidrsubnet offset `64 + index`; explicit indexes prevent CIDR shifts when adding or removing LZs. E.g. { \"us-east-1\" = { \"us-east-1-bos-1a\" = 0, \"us-east-1-mia-1a\" = 1 } }."
  type        = map(map(number))
  default     = {}

  validation {
    condition = alltrue([
      for lz_map in values(var.local_zones) : alltrue([
        for lz in keys(lz_map) : can(regex("^[a-z]{2}-[a-z]+-[0-9]+-[a-z]+-[0-9]+[a-z]$", lz))
      ])
    ])
    error_message = "Each Local Zone name must match the AWS Local Zone pattern, e.g. us-east-1-bos-1a."
  }

  validation {
    condition = alltrue([
      for lz_map in values(var.local_zones) : alltrue([
        for index in values(lz_map) : index >= 0 && index <= 191
      ])
    ])
    error_message = "Each Local Zone index must be between 0 and 191 (cidrsubnet offset = 64 + index, capped by the 8-bit subnet block)."
  }

  validation {
    condition = alltrue([
      for lz_map in values(var.local_zones) :
      length(values(lz_map)) == length(distinct(values(lz_map)))
    ])
    error_message = "Local Zone indexes must be unique within each parent region."
  }
}

##############################
##                          ##
##   CPX (Guac) Variables   ##
##                          ##
##############################

variable "deploy_cpx" {
  description = "Whether or not to deploy CPX resources"
  type        = bool
  default     = false
}

variable "cpx_instance_type" {
  description = ""
  type        = string
  default     = "t3.large"
}

variable "cpx_min_size" {
  description = "Minimum and initial number of CPX instances per zone"
  type        = number
  default     = 1
}

variable "cpx_max_size" {
  description = "Maximum number of CPX instances per zone"
  type        = number
  default     = 3
}

variable "cpx_volume_size" {
  description = "Root volume size of CPX instances in GBs"
  type        = number
  default     = 80
}

variable "cpx_additional_install_arguments" {
  description = "Additional arguments to send to the Kasm Connection Proxy (CPX) for advanced installations"
  type        = string
  default     = "-O"

  validation {
    condition     = var.cpx_additional_install_arguments == "" || can(regex("^[\\d\\w]*", var.cpx_additional_install_arguments))
    error_message = "The cpx_additional_install_arguments variable can only be valid Kasm arguments. Refer to the Kasm install documentation for additional details."
  }
}

##############################
##                          ##
##    Database Variables    ##
##                          ##
##############################

variable "db_block_volume_size" {
  description = "The size of the extra block volume for the database instacne"
  type        = number
  default     = 100
}

variable "db_instance_type" {
  description = "The instance size for the DB instance"
  type        = string
  default     = "t3.large"
}

variable "number_of_allowed_db_connections" {
  description = "Number of Kasm DB connections to allow for DB Optimization"
  type        = number
  default     = null
}

variable "database_additional_install_arguments" {
  description = "Additional arguments to send to the Kasm Database for advanced installations"
  type        = string
  default     = "-O"

  validation {
    condition     = var.database_additional_install_arguments == "" ? true : can(regex("^[\\d\\w]*", var.database_additional_install_arguments))
    error_message = "The database_additional_install_arguments variable can only be valid Kasm arguments. Refer to the Kasm install documentation for additional details."
  }
}

##############################
##                          ##
##      Proxy Variables     ##
##                          ##
##############################

variable "proxy_instance_type" {
  description = ""
  type        = string
  default     = "t3.large"
}

variable "proxy_min_size" {
  description = "Minimum and initial number of proxies per secondary region"
  type        = number
  default     = 2
}

variable "proxy_max_size" {
  description = "Maximum number of proxies per secondary region"
  type        = number
  default     = 5
}

variable "proxy_volume_size" {
  description = "Root volume size of proxy instances in GBs"
  type        = number
  default     = 80
}

variable "proxy_additional_install_arguments" {
  description = "Additional arguments to send to the Kasm Proxy-only nodes for advanced installations"
  type        = string
  default     = "-O"

  validation {
    condition     = var.proxy_additional_install_arguments == "" || can(regex("^[\\d\\w]*", var.proxy_additional_install_arguments))
    error_message = "The proxy_additional_install_arguments variable can only be valid Kasm arguments. Refer to the Kasm install documentation for additional details."
  }
}

##############################
##                          ##
##     Webapp Variables     ##
##                          ##
##############################

variable "webapp_instance_type" {
  description = "Instance type for the webapp (Kasm API / manager) autoscaling groups"
  type        = string
  default     = "t8i.medium"
}

variable "webapp_min_size" {
  description = "Minimum and initial number of webapps per zone"
  type        = number
  default     = 2
}

variable "webapp_max_size" {
  description = "Maximum number of webapps per zone"
  type        = number
  default     = 5
}

variable "webapp_volume_size" {
  description = "Root volume size of webapp instances in GBs"
  type        = number
  default     = 80
}

variable "webapp_additional_install_arguments" {
  description = "Additional arguments to send to the Kasm WebApp for advanced installations"
  type        = string
  default     = "-O"

  validation {
    condition     = var.webapp_additional_install_arguments == "" ? true : can(regex("^[\\d\\w]*", var.webapp_additional_install_arguments))
    error_message = "The webapp_additional_install_arguments variable can only be valid Kasm arguments. Refer to the Kasm install documentation for additional details."
  }
}

##############################
##                          ##
##  Userdata Bootstrap Vars ##
##                          ##
##############################

variable "kasminit_secret_arns" {
  description = "Additional Secrets Manager secret ARNs the instance roles may read at boot (e.g. secrets a wrapper's userdata fetches). This deployment's system credentials secret is always included."
  type        = list(string)
  default     = []
}

variable "kasminit_kms_key_arns" {
  description = "KMS key ARNs the instance roles may use for kms:Decrypt on kasminit_secret_arns encrypted with a customer-managed key."
  type        = list(string)
  default     = []
}

variable "userdata_template_vars" {
  description = "Extra template variables merged into every userdata templatefile() call, for wrapper-supplied userdata (use_parent_userdata = true) that needs values this module does not define. Module-defined keys take precedence."
  type        = map(string)
  default     = {}
}

variable "docker_login" {
  description = "Enable Docker Hub login on all instances. Required when deploying a custom/dev build that pulls images from a private registry."
  type        = bool
  default     = false
}

variable "install_sysbox" {
  description = "Whether or not to install GPU libraries on the Kasm Agent"
  type        = bool
  default     = false
}

variable "enable_enhanced_db_monitoring" {
  description = "When true, installs pg_stat_statements and creates the db-o11y observability user in PostgreSQL with pg_monitor and pg_read_all_stats grants. VM database only."
  type        = bool
  default     = false
}

variable "kasm_db_o11y_password" {
  description = "Password for the db-o11y PostgreSQL observability user. Auto-generated when empty and enable_enhanced_db_monitoring is true."
  type        = string
  #sensitive   = true
  default = ""

  validation {
    condition     = var.kasm_db_o11y_password == "" || can(regex("^[a-zA-Z0-9]{12,40}", var.kasm_db_o11y_password))
    error_message = "The kasm_db_o11y_password must be between 12 and 40 alphanumeric characters."
  }
}

#######################################
##                                   ##
##           WAF Variables           ##
##                                   ##
#######################################

variable "deploy_waf" {
  description = "Used to deploy WAF in front of public load balancers"
  type        = bool
}

variable "waf_bypass_ips" {
  description = "Source CIDRs that skip the managed WAF rule groups, the admin-path restriction and maintenance mode"
  type        = list(string)

  validation {
    condition     = alltrue([for subnet in var.waf_bypass_ips : can(cidrhost(subnet, 0))])
    error_message = "One of the waf_bypass_ips values in invalid. This variable should be a list of valid Subnet CIDRs."
  }
}

variable "waf_default_action" {
  description = "What the managed WAF rule groups do with a match: deny blocks it, inspect only counts it"
  type        = string
  default     = "inspect"

  validation {
    condition     = contains(["deny", "inspect"], var.waf_default_action)
    error_message = "waf_default_action must be deny or inspect."
  }
}

variable "enable_waf_rate_limiting" {
  description = "Rate limit logins and API requests per source address at the WAF"
  type        = bool
  default     = true
}

variable "restrict_admin_access" {
  description = "Answer 401 on paths containing admin or public to everyone not in waf_bypass_ips"
  type        = bool
  default     = false
}

variable "kasm_maintenance_mode" {
  description = "Send everyone not in waf_bypass_ips to maintenance_url"
  type        = bool
  default     = false
}

variable "maintenance_url" {
  description = "Where maintenance mode sends users"
  type        = string
  default     = ""

  validation {
    condition     = !var.kasm_maintenance_mode || can(regex("^https?://[^\\s\"'<>]+$", var.maintenance_url))
    error_message = "kasm_maintenance_mode needs maintenance_url set to an http(s) URL."
  }
}

variable "enable_waf_logging" {
  description = "Send WAF request logs to a CloudWatch log group in each region"
  type        = bool
  default     = true
}

variable "waf_log_retention_days" {
  description = "Days to keep the WAF request logs"
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.waf_log_retention_days)
    error_message = "waf_log_retention_days must be a retention period CloudWatch Logs supports."
  }
}

variable "waf_ip_block_lists" {
  description = "IPv4 CIDRs the WAF blocks, grouped under any names"
  type        = map(list(string))
  default     = {}
}

variable "waf_extra_rule_group_arns" {
  description = "Rule groups added to a region's web ACL: region => name => ARN, evaluated in name order"
  type        = map(map(string))
  default     = {}

  validation {
    condition     = alltrue(flatten([for groups in values(var.waf_extra_rule_group_arns) : [for name in keys(groups) : can(regex("^[A-Za-z0-9_-]{1,64}$", name))]]))
    error_message = "waf_extra_rule_group_arns names take letters, numbers, hyphens and underscores."
  }
}

variable "waf_global_ip_block_list_name" {
  description = "Name of an existing IPv4 WAF IP set in every region with a web ACL; its sources are denied ahead of every other rule. null adds no such rule"
  type        = string
  default     = null
}

variable "waf_global_ip_allow_list_name" {
  description = "Name of an existing IPv4 WAF IP set in every region with a web ACL; its sources skip the operator block lists, admin paths and maintenance mode. null exempts nobody"
  type        = string
  default     = null
}

variable "enable_lb_access_logs" {
  description = "Write ALB access logs to an S3 bucket in each region"
  type        = bool
  default     = false
}

variable "access_log_retention_in_days" {
  description = "Days to keep the ALB access logs"
  type        = number
  default     = 30

  validation {
    condition     = var.access_log_retention_in_days >= 1
    error_message = "access_log_retention_in_days must be at least 1."
  }
}

variable "enable_vpc_flow_logs" {
  description = "Write VPC flow logs to a CloudWatch log group in each region"
  type        = bool
  default     = false
}

variable "vpc_flow_log_retention_in_days" {
  description = "Days to keep the VPC flow logs"
  type        = number
  default     = 30
  nullable    = false

  validation {
    condition     = contains([30, 60, 90, 120, 150, 180], var.vpc_flow_log_retention_in_days)
    error_message = "vpc_flow_log_retention_in_days must be 30, 60, 90, 120, 150 or 180."
  }
}

## Per-role userdata template script paths, relative to var.userdata_dir.
## Standalone child deployments default var.userdata_dir to this module's
## userdata directory and default these filenames to the bundled standalone
## scripts. A wrapping module can pass its own userdata directory and filenames.

variable "userdata_dir" {
  description = "Directory containing userdata templates. Empty string defaults to this module's ./userdata directory for standalone child deployments."
  type        = string
  default     = ""
}

variable "agent_userdata_file" {
  description = "Path under ./userdata/ for the autoscale agent userdata template; comment and blank lines are dropped when it is rendered."
  type        = string
  default     = "autoscale_agent_userdata.sh"
}

variable "bastion_userdata_file" {
  description = "Path under ./userdata/ for the bastion userdata template."
  type        = string
  default     = "bastion_userdata.sh"
}

variable "cpx_userdata_file" {
  description = "Path under ./userdata/ for the CPX (guac) userdata template."
  type        = string
  default     = "cpx_userdata.sh"
}

variable "db_userdata_file" {
  description = "Path under ./userdata/ for the database userdata template."
  type        = string
  default     = "database_userdata.sh"
}

variable "clickhouse_userdata_file" {
  description = "Path under ./userdata/ for the ClickHouse userdata template."
  type        = string
  default     = "clickhouse_userdata.sh"
}

variable "db_init_userdata_file" {
  description = "Path under ./userdata/ for the remote DB init userdata template."
  type        = string
  default     = "db_init_userdata.sh"
}

variable "proxy_userdata_file" {
  description = "Path under ./userdata/ for the proxy userdata template."
  type        = string
  default     = "proxy_userdata.sh"
}

variable "webapp_userdata_file" {
  description = "Path under ./userdata/ for the webapp/manager userdata template."
  type        = string
  default     = "webapp_userdata.sh"
}

variable "windows_userdata_file" {
  description = "Path under ./userdata/ for the Windows agent userdata template."
  type        = string
  default     = "windows_userdata.ps1"
}

#######################################
##                                   ##
##   Preseed / OTP                   ##
##                                   ##
#######################################

variable "api_preseeds" {
  description = "Kasm API accounts to seed into default_properties.yaml, keyed by a stable name. A password is generated per entry. Empty by default."
  type = map(object({
    api_key     = string
    name        = string
    permissions = optional(list(string), [])
    expires     = optional(string, null)
    enabled     = optional(bool, true)
    read_only   = optional(bool, true)
  }))
  default = {}
}

variable "kasm_system_otp_code" {
  description = "Optional one-time-password seed for the Kasm system user. Empty disables the OTP section in generated credentials."
  type        = string
  default     = ""
}
