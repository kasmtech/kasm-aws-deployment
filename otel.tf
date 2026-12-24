#########################################################################################
##                                                                                     ##
##  Kasm 1.20 OpenTelemetry wiring. Every role runs an OTel collector. The webapps     ##
##  run the central one; the database, agents, CPX and proxies forward to it over      ##
##  OTLP/gRPC on TCP 4317, authenticated with a shared bearer token.                   ##
##                                                                                     ##
#########################################################################################

locals {
  ## var.enable_kasm_otel overrides the version detection (for develop or custom builds)
  kasm_otel_enabled = var.enable_kasm_otel != null ? var.enable_kasm_otel : local.kasm_release_is_1_20_plus

  ## Where a zone's collectors send telemetry: the collector load balancer in the region
  ## that hosts the zone's webapps (the collector appends :4317)
  otel_collector_hostname = {
    for zone, region in local.webapp_placement_resolved : zone => "otel-${region}.${local.private_domain}"
  }

  ## Boot script values for the roles that forward to the central collector, per zone key
  otel_remote_template_vars = {
    for zone, hostname in local.otel_collector_hostname : zone => {
      OTEL_ENABLED            = tostring(local.kasm_otel_enabled)
      OTEL_COLLECTOR_HOSTNAME = local.kasm_otel_enabled ? hostname : ""
    }
  }

  ## Boot script values for the webapps, which run the central collector
  otel_webapp_template_vars = merge(local.clickhouse_webapp_template_vars, {
    OTEL_ENABLED          = tostring(local.kasm_otel_enabled)
    OTEL_FORWARD_ENDPOINT = var.otel_forward_endpoint
  })

  ## Regions that get a collector load balancer: those hosting webapps, when the feature is on
  otel_collector_lb_regions = local.kasm_otel_enabled ? local.webapp_placement_regions : toset([])

  ## The collector load balancer's own security group: collectors anywhere in the
  ## deployment may reach it on 4317. The webapp group admits only this group.
  otel_collector_lb_sg_rules = {
    for region in local.webapp_placement_regions : region => {
      sgid                  = lookup(module.vpc[region].security_group_ids, "otel-collector-lb-security-group", null)
      sg_name               = "otel-collector-lb-security-group"
      enable_default_egress = true
      rules = [
        {
          key         = "otel-from-deployment-vpcs"
          description = "OTel collector ingress from the deployment VPCs"
          type        = "ingress"
          protocol    = "tcp"
          from_port   = 4317
          to_port     = 4317
          cidr_blocks = values(local.vpc_cidr)
        }
      ]
    }
  }

  ## Webapp groups register on the collector target group of their placement region
  otel_target_group_arns = {
    for region in local.webapp_placement_regions : region => local.kasm_otel_enabled ? {
      "otel-collector-tg" = aws_lb_target_group.otel_collector[region].arn
    } : {}
  }
}

## Combinations that would hang the webapp install or leave telemetry with no destination
resource "terraform_data" "otel_input_guards" {
  lifecycle {
    precondition {
      condition     = !var.deploy_clickhouse || local.kasm_otel_enabled
      error_message = "deploy_clickhouse = true needs Kasm 1.20.0 or later (or enable_kasm_otel = true for a custom 1.20 build)."
    }
    precondition {
      condition     = !(local.kasm_release_is_1_20_plus && var.enable_kasm_otel == false)
      error_message = "enable_kasm_otel = false is not supported for Kasm 1.20.0 and later."
    }
    precondition {
      condition     = !(local.kasm_otel_enabled && !var.deploy_clickhouse && var.otel_forward_endpoint == "")
      error_message = "Kasm 1.20 telemetry needs a destination: set otel_forward_endpoint or deploy_clickhouse = true."
    }
  }
}

## An ALB cannot carry TCP 4317, so each region that hosts webapps gets an internal
## network load balancer in front of the central collectors. It is created with a security
## group because one cannot be added to a network load balancer later.
resource "aws_lb" "otel_collector" {
  for_each = local.otel_collector_lb_regions

  name                             = "otel-collector-lb"
  internal                         = true
  load_balancer_type               = "network"
  security_groups                  = [module.vpc[each.key].security_group_ids["otel-collector-lb-security-group"]]
  subnets                          = local.private_lb_subnet_ids_by_placement[each.key]
  enable_cross_zone_load_balancing = true

  provider = aws.regions[each.key]
}

resource "aws_lb_target_group" "otel_collector" {
  for_each = local.otel_collector_lb_regions

  name        = "otel-collector-tg"
  port        = 4317
  protocol    = "TCP"
  target_type = "instance"
  vpc_id      = module.vpc[each.key].vpc_id

  ## Checked on the webapp port, not on 4317: the webapp groups use ELB health checks, so
  ## a failed check here replaces the instance, and a collector outage must not do that
  health_check {
    protocol = "TCP"
    port     = var.webapp_health_check.port
  }

  provider = aws.regions[each.key]
}

resource "aws_lb_listener" "otel_collector" {
  for_each = local.otel_collector_lb_regions

  load_balancer_arn = aws_lb.otel_collector[each.key].arn
  port              = 4317
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.otel_collector[each.key].arn
  }

  provider = aws.regions[each.key]
}

resource "aws_route53_record" "otel_collector" {
  for_each = local.otel_collector_lb_regions

  zone_id = aws_route53_zone.private_zone.zone_id
  name    = "otel-${each.key}.${local.private_domain}"
  type    = "A"

  alias {
    name                   = aws_lb.otel_collector[each.key].dns_name
    zone_id                = aws_lb.otel_collector[each.key].zone_id
    evaluate_target_health = true
  }

  provider = aws.regions[var.primary_region]
}
