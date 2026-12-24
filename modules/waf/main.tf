/*
 * Create a custom IP set for management or other IP groupings to use for rules
 */
resource "aws_wafv2_ip_set" "bypass_ips" {
  for_each = var.kasm_ip_set_config

  name               = each.value.name
  description        = each.value.description
  scope              = var.waf_scope
  ip_address_version = each.value.ip_version
  addresses          = var.admin_bypass_ips
}

/*
 * Addresses the operator wants blocked, from every list in var.ip_block_lists
 */
resource "aws_wafv2_ip_set" "block" {
  count = length(var.ip_block_lists) > 0 ? 1 : 0

  name               = "${local.waf_name}-block-list"
  scope              = var.waf_scope
  ip_address_version = "IPV4"
  addresses          = distinct(flatten(values(var.ip_block_lists)))
}

/*
 * IP sets managed outside this module, found by name in this account and region, so their
 * entries change without touching the web ACL. A named set that is missing fails the plan;
 * a null name adds no rule and exempts nobody.
 */
data "aws_wafv2_ip_set" "global_block" {
  count = var.global_ip_block_list_name == null ? 0 : 1

  name  = var.global_ip_block_list_name
  scope = var.waf_scope
}

data "aws_wafv2_ip_set" "global_allow" {
  count = var.global_ip_allow_list_name == null ? 0 : 1

  name  = var.global_ip_allow_list_name
  scope = var.waf_scope
}

/*
 * Create custom WAF rule group for Kasm-specific rules
 */
resource "aws_wafv2_rule_group" "management_bypass" {
  for_each = var.kasm_rule_group_config

  name        = each.key
  description = each.value.description
  scope       = var.waf_scope
  capacity    = each.value.capacity

  rule {
    name     = each.value.rule_name
    priority = each.value.priority

    action {
      allow {}
    }

    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.bypass_ips["ip_set"].arn
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = var.enable_cloudwatch
      sampled_requests_enabled   = var.enable_sampled_requests
      metric_name                = each.value.rule_name
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = var.enable_cloudwatch
    sampled_requests_enabled   = var.enable_sampled_requests
    metric_name                = each.value.name
  }
}

locals {
  ## Create the WAF name if only a prefix is provided
  waf_name = var.name == "" ? "${var.name_prefix}-WAF" : var.name

  ## Added to the managed rule groups' priorities, so they run after the Kasm rules
  managed_group_priority_offset = 10

  ## The allow list's ARN when one is named, else empty
  global_allow_arns = data.aws_wafv2_ip_set.global_allow[*].arn

  ## Managed rules that only count, whatever their group does: the size, missing user agent,
  ## file extension and exploitable path checks, Java deserialization patterns, and admin
  ## paths (restrict_admin_access is what blocks those)
  count_only_rules = {
    AWSManagedRulesAdminProtectionRuleSet = ["AdminProtection_URIPATH"]
    AWSManagedRulesCommonRuleSet = [
      "NoUserAgent_HEADER",
      "RestrictedExtensions_QUERYARGUMENTS",
      "RestrictedExtensions_URIPATH",
      "SizeRestrictions_BODY",
      "SizeRestrictions_Cookie_HEADER",
      "SizeRestrictions_QUERYSTRING",
      "SizeRestrictions_URIPATH",
    ]
    AWSManagedRulesKnownBadInputsRuleSet = [
      "ExploitablePaths_URIPATH",
      "JavaDeserializationRCE_BODY",
      "JavaDeserializationRCE_HEADER",
      "JavaDeserializationRCE_QUERYSTRING",
      "JavaDeserializationRCE_URIPATH",
    ]
  }
}

/*
 * Create WAF ACL rules. They run in this order: the external block list (when named), operator
 * block lists, admin paths, maintenance mode, rate limits, the bypass list, then the managed
 * rule groups. Sources on the external allow list (when named) skip the operator block lists,
 * admin paths and maintenance mode only: they are still rate limited and inspected.
 */
resource "aws_wafv2_web_acl" "acls" {
  name        = local.waf_name
  description = var.description
  scope       = var.waf_scope

  default_action {
    allow {}
  }

  custom_response_body {
    key          = "unauthorized"
    content      = jsonencode({ code = "401", message = "Unauthorized" })
    content_type = "APPLICATION_JSON"
  }

  dynamic "custom_response_body" {
    for_each = var.enable_rate_limiting ? [1] : []
    content {
      key          = "rate-limited"
      content      = jsonencode({ message = var.rate_limit_response_message })
      content_type = "APPLICATION_JSON"
    }
  }

  ## The external block list, when named, answers 401 first, to sources on the bypass and allow lists as well
  dynamic "rule" {
    for_each = data.aws_wafv2_ip_set.global_block

    content {
      name     = "Kasm-Global-IP-Block-List"
      priority = 0

      action {
        block {
          custom_response {
            response_code            = 401
            custom_response_body_key = "unauthorized"
          }
        }
      }

      statement {
        ip_set_reference_statement {
          arn = rule.value.arn
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = "KasmGlobalIPBlockList"
      }
    }
  }

  ## Operator block lists answer 401 next, to sources on the bypass list as well
  dynamic "rule" {
    for_each = aws_wafv2_ip_set.block

    content {
      name     = "Kasm-IP-Block-Lists"
      priority = 1

      action {
        block {
          custom_response {
            response_code            = 401
            custom_response_body_key = "unauthorized"
          }
        }
      }

      statement {
        dynamic "and_statement" {
          for_each = length(local.global_allow_arns) > 0 ? [1] : []

          content {
            statement {
              not_statement {
                statement {
                  ip_set_reference_statement {
                    arn = local.global_allow_arns[0]
                  }
                }
              }
            }

            statement {
              ip_set_reference_statement {
                arn = rule.value.arn
              }
            }
          }
        }

        dynamic "ip_set_reference_statement" {
          for_each = length(local.global_allow_arns) > 0 ? [] : [1]

          content {
            arn = rule.value.arn
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = "KasmIPBlockLists"
      }
    }
  }

  ## Admin paths answer 401 to everyone off the bypass list
  dynamic "rule" {
    for_each = var.restrict_admin_access ? [1] : []

    content {
      name     = "Kasm-Restrict-Admin-Access"
      priority = 2

      action {
        block {
          custom_response {
            response_code            = 401
            custom_response_body_key = "unauthorized"
          }
        }
      }

      statement {
        and_statement {
          statement {
            not_statement {
              statement {
                ip_set_reference_statement {
                  arn = aws_wafv2_ip_set.bypass_ips["ip_set"].arn
                }
              }
            }
          }

          dynamic "statement" {
            for_each = local.global_allow_arns

            content {
              not_statement {
                statement {
                  ip_set_reference_statement {
                    arn = statement.value
                  }
                }
              }
            }
          }

          statement {
            or_statement {
              dynamic "statement" {
                for_each = ["admin", "public"]

                content {
                  byte_match_statement {
                    positional_constraint = "CONTAINS"
                    search_string         = statement.value

                    field_to_match {
                      uri_path {}
                    }

                    text_transformation {
                      priority = 0
                      type     = "URL_DECODE"
                    }
                    text_transformation {
                      priority = 1
                      type     = "LOWERCASE"
                    }
                  }
                }
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = "KasmRestrictAdminAccess"
      }
    }
  }

  ## Maintenance mode: everyone off the bypass list is sent to the maintenance page
  dynamic "rule" {
    for_each = var.maintenance_mode ? [1] : []

    content {
      name     = "Kasm-Maintenance-Mode"
      priority = 3

      action {
        block {
          custom_response {
            response_code = 307

            response_header {
              name  = "Location"
              value = var.maintenance_url
            }
          }
        }
      }

      statement {
        dynamic "and_statement" {
          for_each = length(local.global_allow_arns) > 0 ? [1] : []

          content {
            dynamic "statement" {
              for_each = concat([aws_wafv2_ip_set.bypass_ips["ip_set"].arn], local.global_allow_arns)

              content {
                not_statement {
                  statement {
                    ip_set_reference_statement {
                      arn = statement.value
                    }
                  }
                }
              }
            }
          }
        }

        dynamic "not_statement" {
          for_each = length(local.global_allow_arns) > 0 ? [] : [1]

          content {
            statement {
              ip_set_reference_statement {
                arn = aws_wafv2_ip_set.bypass_ips["ip_set"].arn
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = "KasmMaintenanceMode"
      }
    }
  }

  ## Login rate limit per source address: HTTP 429 with Retry-After. The rate limits also
  ## apply to sources on the bypass list.
  dynamic "rule" {
    for_each = var.enable_rate_limiting ? [1] : []

    content {
      name     = "Kasm-Auth-Rate-Limit"
      priority = 4

      action {
        block {
          custom_response {
            response_code            = 429
            custom_response_body_key = "rate-limited"

            response_header {
              name  = "Retry-After"
              value = tostring(var.rate_limit_retry_after_seconds)
            }
          }
        }
      }

      statement {
        rate_based_statement {
          aggregate_key_type    = "IP"
          evaluation_window_sec = 60
          limit                 = var.auth_rate_limit

          scope_down_statement {
            byte_match_statement {
              positional_constraint = "EXACTLY"
              search_string         = "/api/authenticate"

              field_to_match {
                uri_path {}
              }

              text_transformation {
                priority = 0
                type     = "LOWERCASE"
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = "KasmAuthRateLimit"
      }
    }
  }

  ## API rate limit per source address: HTTP 401
  dynamic "rule" {
    for_each = var.enable_rate_limiting ? [1] : []

    content {
      name     = "Kasm-API-Rate-Limit"
      priority = 5

      action {
        block {
          custom_response {
            response_code            = 401
            custom_response_body_key = "unauthorized"
          }
        }
      }

      statement {
        rate_based_statement {
          aggregate_key_type    = "IP"
          evaluation_window_sec = 60
          limit                 = var.api_rate_limit

          scope_down_statement {
            or_statement {
              dynamic "statement" {
                for_each = ["/api/", "/manager_api/"]

                content {
                  byte_match_statement {
                    positional_constraint = "CONTAINS"
                    search_string         = statement.value

                    field_to_match {
                      uri_path {}
                    }

                    text_transformation {
                      priority = 0
                      type     = "LOWERCASE"
                    }
                  }
                }
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = "KasmApiRateLimit"
      }
    }
  }

  ## Sources on the bypass list skip the managed rule groups
  dynamic "rule" {
    for_each = var.kasm_rule_group_config

    content {
      name     = rule.value.rule_name
      priority = 6 + rule.value.priority

      override_action {
        none {}
      }

      statement {
        rule_group_reference_statement {
          arn = aws_wafv2_rule_group.management_bypass[(rule.key)].arn
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = rule.value.rule_name
      }
    }
  }

  dynamic "rule" {
    for_each = var.aws_managed_rule_atp

    content {
      name     = rule.value.name
      priority = rule.value.priority + local.managed_group_priority_offset

      override_action {
        dynamic "none" {
          for_each = var.detect_only ? [] : [1]
          content {}
        }
        dynamic "count" {
          for_each = var.detect_only ? [1] : []
          content {}
        }
      }

      statement {
        managed_rule_group_statement {
          name        = rule.value.rule_name
          vendor_name = rule.value.vendor

          managed_rule_group_configs {
            login_path = rule.value.login_path
          }
          managed_rule_group_configs {
            payload_type = rule.value.payload_type
          }
          managed_rule_group_configs {
            username_field {
              identifier = rule.value.username
            }
          }
          managed_rule_group_configs {
            password_field {
              identifier = rule.value.password
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = rule.value.rule_name
      }
    }
  }

  dynamic "rule" {
    for_each = var.aws_managed_rule_bots

    content {
      name     = rule.value.name
      priority = rule.value.priority + local.managed_group_priority_offset

      override_action {
        dynamic "none" {
          for_each = var.detect_only ? [] : [1]
          content {}
        }
        dynamic "count" {
          for_each = var.detect_only ? [1] : []
          content {}
        }
      }

      statement {
        managed_rule_group_statement {
          name        = rule.value.rule_name
          vendor_name = var.vendor_name

          managed_rule_group_configs {
            aws_managed_rules_bot_control_rule_set {
              inspection_level = rule.value.inspection_level
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = rule.value.rule_name
      }
    }
  }

  dynamic "rule" {
    for_each = var.aws_managed_rule_sets_with_defaults

    content {
      name     = rule.value.name
      priority = rule.value.priority + 4 + local.managed_group_priority_offset

      override_action {
        dynamic "none" {
          for_each = var.detect_only ? [] : [1]
          content {}
        }
        dynamic "count" {
          for_each = var.detect_only ? [1] : []
          content {}
        }
      }

      statement {
        managed_rule_group_statement {
          name        = rule.value.rule_name
          vendor_name = var.vendor_name

          dynamic "rule_action_override" {
            for_each = lookup(local.count_only_rules, rule.value.rule_name, [])

            content {
              name = rule_action_override.value

              action_to_use {
                count {}
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = rule.value.rule_name
      }
    }
  }

  ## Operator rule groups, after everything else, in name order (priorities 60 and up)
  dynamic "rule" {
    for_each = { for index, name in sort(keys(var.extra_rule_group_arns)) : name => index }

    content {
      name     = rule.key
      priority = 60 + rule.value

      override_action {
        none {}
      }

      statement {
        rule_group_reference_statement {
          arn = var.extra_rule_group_arns[rule.key]
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = var.enable_cloudwatch
        sampled_requests_enabled   = var.enable_sampled_requests
        metric_name                = rule.key
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = var.enable_cloudwatch
    sampled_requests_enabled   = var.enable_sampled_requests
    metric_name                = local.waf_name
  }
}

/*
 * Associate load balancers with WAF
 */
resource "aws_wafv2_web_acl_association" "lbs" {
  for_each = var.load_balancer_arns

  resource_arn = each.value
  web_acl_arn  = aws_wafv2_web_acl.acls.arn
}

/*
 * Configure WAF logging
 */
resource "aws_wafv2_web_acl_logging_configuration" "kasm_waf_logging" {
  count = var.enable_logging || var.log_to_s3 ? 1 : 0

  log_destination_configs = compact([var.waf_s3_bucket_arn, var.enable_logging ? aws_cloudwatch_log_group.this[0].arn : ""])
  resource_arn            = aws_wafv2_web_acl.acls.arn

  ## Session cookies and credentials stay out of the logs
  dynamic "redacted_fields" {
    for_each = ["authorization", "cookie"]

    content {
      single_header {
        name = redacted_fields.value
      }
    }
  }
}

/*
 * Setup CloudWatch Log group for WAF logs
 */
resource "aws_cloudwatch_log_group" "this" {
  count = var.enable_logging ? 1 : 0

  ## WAF only logs to groups whose name starts with aws-waf-logs-
  name              = "aws-waf-logs-${local.waf_name}"
  retention_in_days = var.log_retention_days
}


