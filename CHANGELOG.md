# Changelog

All notable changes to this repo are documented in this file.

Tags follow the pattern `<kasm_version>-<revision>` — e.g. `1.19.0-2` is the second
tagged revision built against Kasm Workspaces 1.19.0

Releases are cut from the `main` branch: merging a change that adds new
`## <version>` sections to the top of this file automatically creates the matching
git tags and GitLab releases; each tag's pipeline then publishes that module version — see
[Releases](./README.md#releases).

-----

## 1.19.0-4

- Boot scripts read every credential from Secrets Manager with the instance role (`SM_REGION`, `SM_SYSTEM_CRED_ID`; the database also `SM_USER_CRED_ID` and `SM_ADMIN_CRED_ID`; the bastion `SM_SSH_KEYS_ID`) instead of taking it as a template variable, so no password, token or private key is in user data or on an installer command line that another process could read. `otel_forward_token` joins the system credentials secret. Custom scripts that still read `KASM_DB_PASS`, `KASM_SERVICE_TOKEN`, `KASM_MANAGER_TOKEN`, `KASM_ADMIN_PASS`, `KASM_USER_PASS`, `DB_O11Y_PASSWORD`, `OTEL_TOKEN`, `OTEL_DB_MONITOR_PASSWORD`, `OTEL_FORWARD_TOKEN`, `CLICKHOUSE_PASSWORD`, `CLICKHOUSE_READER_PASSWORD`, `MANAGEMENT_SSH_PRIVATE_KEY` or `AGENT_SSH_PRIVATE_KEY` as template variables must fetch them the same way. The autoscaled agent keeps Kasm's `{manager_token}` placeholder, filled in by Kasm at launch
- The DB preseed objects are uploaded with SSE-KMS (`db_preseed_kms_key_arn`, default the account's `aws/s3` key) and the database host's bucket permissions are limited to the deployment's own `aws/<customer>/` prefix
- `waf_default_action` defaults to `inspect`
- The security group rule key `ssh-from-bastion-drg` is now `ssh-from-bastion-subnets`; that rule is recreated once on an existing deployment
- Every region's web ACL can apply two IPv4 IP sets that exist outside this module, named by `waf_global_ip_block_list_name` and `waf_global_ip_allow_list_name` and found in the deployment's own account and region: sources in the block list are denied (401) ahead of every other rule, and sources in the allow list skip the operator block lists, the admin-path restriction and maintenance mode (they are still rate limited and inspected by the managed rule groups). Both are unset by default and change nothing; a named set must exist in every region with a web ACL or the plan fails. The other rules move down one priority
- New opt-in VPC flow logs to a CloudWatch log group in every region (`enable_vpc_flow_logs`, `vpc_flow_log_retention_in_days`, 30 by default); off by default, so existing plans do not change
- New deployments request their ACM certificate with an ECDSA P-384 (secp384r1) key instead of RSA 2048 (`certificate_key_algorithm`); a deployed certificate keeps its key. To move an existing deployment: `tofu apply -replace='module.kasm_domain_cert["<region>"].aws_acm_certificate.cert'` per region, which issues and validates the new certificate before the listeners switch to it
- ALB HTTPS listeners accept TLS 1.3 only (`ELBSecurityPolicy-TLS13-1-3-PQ-2025-09`, with hybrid post-quantum key exchange): the new default of `public_lb_ssl_policy`, which now sets the private ALBs too (they took the AWS default policy with TLS 1.0 and 1.1). To keep a deployment on TLS 1.2 and 1.3, set `public_lb_ssl_policy = "ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09"`; drop it to move to TLS 1.3 only
- The default Windows image is Windows Server 2025 (`vm_instance_lookups.windows`, was 2019): it connects with TLS 1.3 and stays in mainstream support until November 2029, while Server 2022 left mainstream support in October 2026; the lookup pattern is anchored so it cannot pick Amazon's `BIOS-` or `TPM-` variants of the same image
- Seeded group All Site Users requires two-factor authentication, so every seeded user enrols at first login (was Administrators only)
- Instances of the webapp, CPX and proxy groups carry the group's name without its `-asg` suffix as their `Name` tag; tag changes on existing groups are no longer ignored (the groups' tags are only the module's two), so the rename reaches deployed groups on their next apply
- New outputs `aws_account_id`, `region_kasm_zone_names`, `route53_zone_name`, `route53_name_servers`, `route53_parent_zone_id`, `route53_public_lb_dns_records`, `route53_upstream_auth_dns_records`, `route53_query_log_group_name`, `clickhouse_private_hostnames`, `otel_collector_hostnames` and `kasm_zone_details`, a deployment summary; `kasm_zones` is unchanged
- The per-zone public DNS records are written with the DNS provider (`dns_aws_profile`), like the public zone itself, so a zone in another account works
- `db_backup_bucket_region` names the region of `db_backup_bucket_name` and is required (no default: the bucket need not sit in the primary region); the DB preseed upload and the database host's downloads and backups use it
- DB preseed is merged over the release's own seed (`modules/preseed`); `alembic_version` and `modules/kasm_config` are removed
- Zones, agent autoscale configs and AWS VM provider configs are seeded; new `agent_max_instances`, `agent_volume_size`, `disable_db_logging`
- More than one Kasm zone per region: `zones_per_region`
- Kasm zones are named `aws-<region>` (Local Zones `aws-<local zone>`); `aws_to_kasm_zone_map` is now optional and only overrides a name
- Kasm 1.20 support: `enable_kasm_otel`, `otel_forward_endpoint`, `otel_forward_token`, `deploy_clickhouse` and the `clickhouse_*` inputs
- WAF: `waf_default_action` (`deny` or `inspect`, default `inspect`), `enable_waf_rate_limiting` (on by default), `restrict_admin_access`, `kasm_maintenance_mode`, `maintenance_url`, `enable_waf_logging` (on by default, `cookie` and `authorization` headers redacted), `waf_ip_block_lists`, `waf_extra_rule_group_arns`
- WAF: the known bad inputs, common, admin protection and SQL injection managed rule groups are now applied; all four were declared with the Linux rule group's name
- WAF: thirteen rules of those groups only count: the size, missing user agent, file extension and exploitable path checks, Java deserialization patterns and admin paths
- WAF rule order: block lists (now answering 401), admin paths, maintenance mode, rate limits, the bypass list, then the managed rule groups; the rate limits also apply to the bypass list
- Logs: `enable_lb_access_logs`; Route 53 query logging (`route53_query_logging_enabled`, on by default)
- New inputs: `certificate_arns`, `agent_type`, and minimum, maximum and volume size inputs for webapps, CPX and proxies
- Seeded agent capacity and standby: `agent_cores_override`, `agent_memory_override_gb`, `agent_standby_cores`, `agent_standby_memory_mb`
- Bastion host: `deploy_bastion` and `bastion_instance_type`; `public_ssh_ingress_ips` now defaults to none
- `agent_instance_type`, `cpx_instance_type`, `db_instance_type` and `proxy_instance_type` default to `t3.large` (was `t3.medium`)
- Autoscaled instances and their volumes carry the provider's default tags
- Database and ClickHouse data volumes carry the tag `kasm_backup_policy = kasm_db`, for a snapshot policy defined once per account and Region
- `kasm_role` tag on webapp, CPX, proxy, database, ClickHouse and bastion instances, and in the seeded agent tags
- Agents Kasm launches expose their tags in instance metadata: an AWS config override in the seeded VM provider configs, the Secrets Manager autoscale entries and the new `autoscale_agent_config_override` output
- ARM instance types: a tier whose instance type is ARM takes an ARM image; `vm_instance_lookups` gains `arm_image_regex`
- Fixes: EFS mount targets, ACM validation wait, `db_block_volume_size`, `customer_name` validation, secondary-region `proxy_hostname`, persistent-profile S3 policy created with `s3_persistent_profiles`, agent startup script rendered under the EC2 user data limit

## 1.19.0-3

- Nitro instance types keep the previous TCP established timeout

## 1.19.0-2

- Legacy (EC2) database deployment

## 1.19.0-1

- First release for Kasm Workspaces 1.19.0
