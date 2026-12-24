# waf

A regional AWS WAFv2 web ACL for the Kasm public load balancers of one region.

Rules run in this order: an external block list (when named), the operator block lists,
the admin-path restriction, maintenance mode, the login and API rate limits, the bypass
rule group, the AWS managed rule groups, then any extra rule groups in name order. Sources
on the bypass list skip the managed rule groups, the admin-path restriction and maintenance
mode. Sources on an external allow list (when named) skip the operator block lists, the
admin-path restriction and maintenance mode; both lists are still rate limited.

## Requirements

| Name | Version |
|------|---------|
| aws | ~> 5.0 |

## Resources

| Name | Type |
|------|------|
| aws_cloudwatch_log_group.this | resource |
| aws_wafv2_ip_set.block | resource |
| aws_wafv2_ip_set.bypass_ips | resource |
| aws_wafv2_rule_group.management_bypass | resource |
| aws_wafv2_web_acl.acls | resource |
| aws_wafv2_web_acl_association.lbs | resource |
| aws_wafv2_web_acl_logging_configuration.kasm_waf_logging | resource |
| aws_wafv2_ip_set.global_allow | data source |
| aws_wafv2_ip_set.global_block | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| load_balancer_arns | Load balancers to associate with the web ACL, keyed by a name known at plan time | `map(string)` | n/a | yes |
| admin_bypass_ips | Source CIDRs that skip the managed rule groups, the admin-path restriction and maintenance mode | `list(string)` | n/a | yes |
| waf_s3_bucket_arn | S3 log bucket ARN for WAF logs (unused unless `log_to_s3`) | `string` | n/a | yes |
| name | Name of the web ACL; empty derives one from `name_prefix` | `string` | `""` | no |
| description | Description of the web ACL | `string` | `""` | no |
| name_prefix | Prefix for generated names | `string` | `""` | no |
| waf_scope | WAF scope; only `REGIONAL` is supported | `string` | `"REGIONAL"` | no |
| vendor_name | Vendor of the managed rule groups; only `AWS` is supported | `string` | `"AWS"` | no |
| enable_sampled_requests | Keep sampled requests for the web ACL and its rules | `bool` | `true` | no |
| enable_cloudwatch | Publish CloudWatch metrics for the web ACL and its rules | `bool` | `false` | no |
| log_to_s3 | Send WAF logs to an S3 bucket (its name must begin with `aws-waf-logs-`) | `bool` | `false` | no |
| aws_managed_rule_sets_with_defaults | AWS managed rule groups applied with default settings (name, rule_name, priority) | `list(object)` | IP reputation, Linux, known bad inputs, common, admin protection, SQLi | no |
| kasm_ip_set_config | The bypass IP set (name, ip_version, description) | `map(object)` | `Kasm-Management-WAF-Bypass-IPs` | no |
| kasm_rule_group_config | The bypass rule group (name, description, capacity, rule_name, priority) | `map(object)` | `KASM-KasmWAFBypassRuleGroup` | no |
| aws_managed_rule_atp | Settings of the AWS account takeover prevention rule group | `map(object)` | login path `/api/authenticate`, JSON `/username` and `/password` | no |
| aws_managed_rule_bots | Settings of the AWS bot control rule group | `map(object)` | `COMMON` inspection | no |
| detect_only | Count matches of the managed rule groups instead of blocking | `bool` | `false` | no |
| maintenance_mode | Send everyone off the bypass and allow lists to `maintenance_url` | `bool` | `false` | no |
| maintenance_url | Where maintenance mode sends users | `string` | `""` | no |
| restrict_admin_access | Answer 401 on paths containing `admin` or `public` to everyone off the bypass and allow lists | `bool` | `false` | no |
| enable_rate_limiting | Rate limit logins and API requests per source address | `bool` | `false` | no |
| auth_rate_limit | Requests per minute to `/api/authenticate` allowed from one address (429 above it) | `number` | `30` | no |
| api_rate_limit | Requests per minute to `/api/` and `/manager_api/` paths allowed from one address (401 above it) | `number` | `1000` | no |
| rate_limit_response_message | Message returned with HTTP 429 | `string` | `"Too many requests, please try again later."` | no |
| rate_limit_retry_after_seconds | `Retry-After` value returned with HTTP 429 | `number` | `20` | no |
| enable_logging | Send the web ACL's request logs to a CloudWatch log group (`cookie` and `authorization` headers redacted) | `bool` | `false` | no |
| log_retention_days | Days to keep the request logs | `number` | `30` | no |
| ip_block_lists | IPv4 CIDRs to block (401), grouped under any names | `map(list(string))` | `{}` | no |
| global_ip_block_list_name | Name of an existing IPv4 IP set in this region whose sources are denied ahead of every other rule; null adds no such rule | `string` | `null` | no |
| global_ip_allow_list_name | Name of an existing IPv4 IP set in this region whose sources skip the operator block lists, admin paths and maintenance mode; null exempts nobody | `string` | `null` | no |
| extra_rule_group_arns | Rule groups to add to the web ACL: name => ARN, evaluated in name order after everything else | `map(string)` | `{}` | no |

## Outputs

No outputs.
