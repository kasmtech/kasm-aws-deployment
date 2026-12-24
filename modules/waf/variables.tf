variable "load_balancer_arns" {
  description = "Map of load balancers to associate with the WAF, keyed by load balancer name (used as the for_each key, so it must be known at plan time) with the LB ARN as the value."
  type        = map(string)
}

variable "admin_bypass_ips" {
  description = "Source CIDRs that skip the managed rule groups, the admin-path restriction and maintenance mode"
  type        = list(string)
}

# S3 Log Bucket settings
variable "waf_s3_bucket_arn" {
  description = "S3 log bucket ARN where Kasm WAF logs should be sent"
  type        = string
}

# Pre-set values
variable "name" {
  description = "Name for the WAF ACL resource. If unset, the name prefix is used to generate a generic name."
  type        = string
  default     = ""
}

variable "description" {
  description = "Description for the WAF ACL resource"
  type        = string
  default     = ""
}

variable "name_prefix" {
  description = "Kasm project name to use for label and name values"
  type        = string
  default     = ""
}

# Various settings
variable "waf_scope" {
  description = "Scope to use for this WAF deployment"
  type        = string
  default     = "REGIONAL"

  validation {
    condition     = contains(["REGIONAL"], var.waf_scope)
    error_message = "The waf_scope can only be one of REGIONAL or CLOUDFRONT. This deployment doesn't support CLOUDFRONT, so REGIONAL is currently the only supported value."
  }
}

variable "vendor_name" {
  description = "The Vendor name to use for the default rules"
  type        = string
  default     = "AWS"

  validation {
    condition     = var.vendor_name == "AWS" ? true : false
    error_message = "The vendor_name of the rules to apply to the WAF. This deployment currently only supports AWS-managed rules, so the vendor_name value must be AWS."
  }
}

variable "enable_sampled_requests" {
  description = "Use to enable sampled logging in the WAF account. Useful for short-term WAF monitoring of application usage and abuse."
  type        = bool
  default     = true
}

## Enable Cloudwatch logging
variable "enable_cloudwatch" {
  description = "Publish CloudWatch metrics for the web ACL and its rules"
  type        = bool
  default     = false
}

variable "log_to_s3" {
  description = "Use to enable WAF logging to an S3 bucket. NOTE: Bucket hane MUST begin with aws-waf-logs- or this will fail."
  type        = bool
  default     = false
}

# AWS Managed Rule Sets with default settings
variable "aws_managed_rule_sets_with_defaults" {
  description = "AWS managed rule sets to use default settings"
  type = list(object({
    name      = string
    rule_name = string
    priority  = number # Used by AWS to provide inspection order for ACL rules
  }))
  default = [{
    name      = "AWS-AWSManagedRulesAmazonIpReputationList"
    rule_name = "AWSManagedRulesAmazonIpReputationList"
    priority  = 0
    }, {
    name      = "AWS-AWSManagedRulesLinuxRuleSet"
    rule_name = "AWSManagedRulesLinuxRuleSet"
    priority  = 1
    }, {
    name      = "AWS-AWSManagedRulesKnownBadInputsRuleSet"
    rule_name = "AWSManagedRulesKnownBadInputsRuleSet"
    priority  = 2
    }, {
    name      = "AWS-AWSManagedRulesCommonRuleSet"
    rule_name = "AWSManagedRulesCommonRuleSet"
    priority  = 3
    }, {
    name      = "AWS-AWSManagedRulesAdminProtectionRuleSet"
    rule_name = "AWSManagedRulesAdminProtectionRuleSet"
    priority  = 4
    }, {
    name      = "AWS-AWSManagedRulesSQLiRuleSet"
    rule_name = "AWSManagedRulesSQLiRuleSet"
    priority  = 5
    }
  ]
}

## Kasm Admin rule group and IP set used for WAF bypass for Kasm administrative IPs and functions
variable "kasm_ip_set_config" {
  description = "Configuration values for Kasm IP Set to apply to the Kasm management rule for Administrative IP bypass"
  type = map(object({
    name        = string
    ip_version  = string
    description = optional(string)
  }))
  default = {
    ip_set = {
      name        = "Kasm-Management-WAF-Bypass-IPs"
      description = "Kasm SaaS administration IP address to allow to bypass the WAF for management functions"
      ip_version  = "IPV4"
    }
  }
}

variable "kasm_rule_group_config" {
  description = "The Kasm WAF bypass rule group configuration settings"
  type = map(object({
    name        = string
    description = string
    capacity    = number
    rule_name   = string
    priority    = number
  }))
  default = {
    rule_group = {
      name        = "KASM-KasmWAFBypassRuleGroup"
      description = "WAF bypass rule for Kasm SaaS administration"
      capacity    = 50
      rule_name   = "KasmWAFBypassRuleGroup"
      priority    = 0
    }
  }
}

## AWS ATP Rule settings
variable "aws_managed_rule_atp" {
  description = "Kasm settings for AWS-managed Advanced Threat Protection (ATP) rule"
  type = map(object({
    name         = string
    priority     = number
    rule_name    = string
    vendor       = string
    login_path   = string
    payload_type = string
    username     = string
    password     = string
  }))
  default = {
    atp_rule = {
      name         = "AWS-AWSManagedRulesATPRuleSet"
      priority     = 2
      rule_name    = "AWSManagedRulesATPRuleSet"
      vendor       = "AWS"
      login_path   = "/api/authenticate"
      payload_type = "JSON"
      username     = "/username"
      password     = "/password"
    }
  }
}

## AWS Bot Rule settings
variable "aws_managed_rule_bots" {
  description = "Settings for AWS-managed Bot protection rule"
  type = map(object({
    name             = string
    priority         = number
    rule_name        = string
    inspection_level = string
  }))
  default = {
    bots = {
      name             = "AWS-AWSManagedRulesBotControlRuleSet"
      priority         = 3
      rule_name        = "AWSManagedRulesBotControlRuleSet"
      inspection_level = "COMMON"
    }
  }
}

## Kasm rules
variable "detect_only" {
  description = "Count matches of the managed rule groups instead of blocking"
  type        = bool
  default     = false
}

variable "maintenance_mode" {
  description = "Send everyone off the bypass list to maintenance_url"
  type        = bool
  default     = false
}

variable "maintenance_url" {
  description = "Where maintenance mode sends users"
  type        = string
  default     = ""
}

variable "restrict_admin_access" {
  description = "Answer 401 on paths containing admin or public to everyone off the bypass list"
  type        = bool
  default     = false
}

variable "enable_rate_limiting" {
  description = "Rate limit logins and API requests per source address"
  type        = bool
  default     = false
}

variable "auth_rate_limit" {
  description = "Requests per minute to /api/authenticate allowed from one address"
  type        = number
  default     = 30
}

variable "api_rate_limit" {
  description = "Requests per minute to the API paths allowed from one address"
  type        = number
  default     = 1000
}

variable "rate_limit_response_message" {
  description = "Message returned with HTTP 429 when the login rate limit is hit"
  type        = string
  default     = "Too many requests, please try again later."
}

variable "rate_limit_retry_after_seconds" {
  description = "Retry-After value returned with HTTP 429"
  type        = number
  default     = 20
}

variable "enable_logging" {
  description = "Send the web ACL's request logs to a CloudWatch log group"
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Days to keep the web ACL's request logs"
  type        = number
  default     = 30
}

variable "ip_block_lists" {
  description = "IPv4 CIDRs to block, grouped under any names"
  type        = map(list(string))
  default     = {}
}

variable "global_ip_block_list_name" {
  description = "Name of an existing IPv4 IP set in this region whose sources are denied ahead of every other rule; null adds no such rule"
  type        = string
  default     = null
}

variable "global_ip_allow_list_name" {
  description = "Name of an existing IPv4 IP set in this region whose sources skip the operator block lists, admin paths and maintenance mode; null exempts nobody"
  type        = string
  default     = null
}

variable "extra_rule_group_arns" {
  description = "Rule groups to add to the web ACL: name => ARN, evaluated in name order"
  type        = map(string)
  default     = {}
}
