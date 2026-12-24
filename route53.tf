locals {
  delegate_ns_to_parent = var.create_route53_zone && var.parent_dns_zone_name != ""

  kasm_public_dns_zone_data = {
    (var.kasm_domain_name) = {
      comment = "${title(local.standard_customer_name)} - ${title(var.deployment_type)} - ${var.kasm_domain_name}"
      tags = {
        Name = var.kasm_domain_name
      }
    }
  }

  route53_public_zone_id = var.create_route53_zone ? aws_route53_zone.public_zone[0].zone_id : data.aws_route53_zone.public_zone[0].zone_id

  route53_query_logging = var.create_route53_zone && var.route53_query_logging_enabled

  ## ACM certificate per compute region: the caller's, or one created below
  certificate_arns = merge({ for region, cert in module.kasm_domain_cert : region => cert.cert_arn }, var.certificate_arns)
}

resource "aws_route53_zone" "public_zone" {
  count = var.create_route53_zone ? 1 : 0

  name = var.kasm_domain_name

  provider = aws.dns
}

data "aws_route53_zone" "public_zone" {
  count = var.create_route53_zone ? 0 : 1

  name         = var.kasm_domain_name
  private_zone = false

  provider = aws.dns
}


## Route53 delivers public zone query logs only to CloudWatch Logs in us-east-1, in the
## account that owns the zone, so the log group and its resource policy are pinned there.
data "aws_caller_identity" "dns" {
  provider = aws.dns
}

resource "aws_cloudwatch_log_group" "route53_query_log" {
  count = local.route53_query_logging ? 1 : 0

  name              = "/aws/route53/${var.kasm_domain_name}"
  region            = "us-east-1"
  retention_in_days = var.route53_query_log_retention_days

  provider = aws.dns
}

data "aws_iam_policy_document" "route53_query_log" {
  count = local.route53_query_logging && var.create_route53_query_log_resource_policy ? 1 : 0

  statement {
    sid     = "Route53QueryLogging"
    effect  = "Allow"
    actions = ["logs:CreateLogStream", "logs:PutLogEvents"]

    resources = ["arn:aws:logs:us-east-1:${data.aws_caller_identity.dns.account_id}:log-group:/aws/route53/*"]

    principals {
      type        = "Service"
      identifiers = ["route53.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.dns.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:route53:::hostedzone/*"]
    }
  }

  provider = aws.dns
}

resource "aws_cloudwatch_log_resource_policy" "route53_query_log" {
  count = local.route53_query_logging && var.create_route53_query_log_resource_policy ? 1 : 0

  policy_name     = "${local.standard_customer_name}-route53-query-logging"
  policy_document = data.aws_iam_policy_document.route53_query_log[0].json
  region          = "us-east-1"

  provider = aws.dns
}

resource "aws_route53_query_log" "public_zone" {
  count = local.route53_query_logging ? 1 : 0

  zone_id                  = aws_route53_zone.public_zone[0].zone_id
  cloudwatch_log_group_arn = aws_cloudwatch_log_group.route53_query_log[0].arn

  depends_on = [aws_cloudwatch_log_resource_policy.route53_query_log]

  provider = aws.dns
}

## Look up the parent DNS zone in the DNS account so we can delegate the customer subdomain to it.
data "aws_route53_zone" "parent" {
  count = local.delegate_ns_to_parent ? 1 : 0

  name         = var.parent_dns_zone_name
  private_zone = false

  provider = aws.dns
}

## NS delegation record in the parent zone, pointing the customer subdomain at the new public zone's name servers.
resource "aws_route53_record" "ns_delegation" {
  count = local.delegate_ns_to_parent ? 1 : 0

  zone_id = data.aws_route53_zone.parent[0].zone_id
  name    = split(".", var.kasm_domain_name)[0]
  type    = "NS"
  ttl     = 300
  records = aws_route53_zone.public_zone[0].name_servers

  provider = aws.dns
}

resource "aws_route53_zone" "private_zone" {
  name = local.private_domain

  dynamic "vpc" {
    for_each = local.all_regions

    content {
      vpc_id     = module.vpc[vpc.key].vpc_id
      vpc_region = vpc.key
    }
  }

  provider = aws.regions[var.primary_region]
}

module "kasm_domain_cert" {
  source   = "./modules/acm_certificate"
  for_each = setsubtract(local.compute_regions, toset(keys(var.certificate_arns)))

  domain_name               = var.kasm_domain_name
  subject_alternative_names = ["*.${var.kasm_domain_name}"]
  zone_id                   = local.route53_public_zone_id
  key_algorithm             = var.certificate_key_algorithm

  providers = {
    aws.cert = aws.regions[each.key]
    aws.dns  = aws.dns
  }
}
