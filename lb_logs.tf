#########################################################################################
##                                                                                     ##
##  ALB access logs (var.enable_lb_access_logs). ELB writes them to S3 only: one       ##
##  bucket per region with a load balancer, in that region, encrypted with SSE-S3,     ##
##  which is the only encryption ELB supports for access logs.                         ##
##                                                                                     ##
#########################################################################################

locals {
  ## Every region with a public or private load balancer
  lb_regions     = setunion(local.compute_regions, [var.primary_region], local.webapp_placement_regions)
  lb_log_regions = var.enable_lb_access_logs ? local.lb_regions : toset([])

  ## access_logs value for modules/alb, per region and per kind of load balancer
  lb_access_logs = {
    for region in local.lb_regions : region => {
      for kind in ["public", "private"] : kind => var.enable_lb_access_logs ? {
        bucket = aws_s3_bucket_policy.lb_logs[region].bucket
        prefix = kind
      } : {}
    }
  }
}

resource "aws_s3_bucket" "lb_logs" {
  for_each = local.lb_log_regions

  bucket_prefix = "${substr(local.standard_customer_name, 0, 28)}-lb-logs-"
  force_destroy = true

  provider = aws.regions[each.key]

  lifecycle {
    ## S3 bucket names take lower-case letters, numbers and hyphens
    precondition {
      condition     = can(regex("^[a-z0-9-]+$", local.standard_customer_name))
      error_message = "enable_lb_access_logs needs a customer_name of letters, numbers, spaces and hyphens only."
    }
  }
}

resource "aws_s3_bucket_public_access_block" "lb_logs" {
  for_each = local.lb_log_regions

  bucket                  = aws_s3_bucket.lb_logs[each.key].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true

  provider = aws.regions[each.key]
}

resource "aws_s3_bucket_server_side_encryption_configuration" "lb_logs" {
  for_each = local.lb_log_regions

  bucket = aws_s3_bucket.lb_logs[each.key].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }

  provider = aws.regions[each.key]
}

resource "aws_s3_bucket_lifecycle_configuration" "lb_logs" {
  for_each = local.lb_log_regions

  bucket = aws_s3_bucket.lb_logs[each.key].id

  rule {
    id     = "expire-access-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.access_log_retention_in_days
    }
  }

  provider = aws.regions[each.key]
}

data "aws_iam_policy_document" "lb_logs" {
  for_each = local.lb_log_regions

  ## The log delivery service writes under <prefix>/AWSLogs/<account id>/
  statement {
    sid     = "LoadBalancerLogDelivery"
    effect  = "Allow"
    actions = ["s3:PutObject"]
    resources = [
      for kind in ["public", "private"] :
      "${aws_s3_bucket.lb_logs[each.key].arn}/${kind}/AWSLogs/${data.aws_caller_identity.this.account_id}/*"
    ]

    principals {
      type        = "Service"
      identifiers = ["logdelivery.elasticloadbalancing.amazonaws.com"]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.lb_logs[each.key].arn, "${aws_s3_bucket.lb_logs[each.key].arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  provider = aws.regions[each.key]
}

resource "aws_s3_bucket_policy" "lb_logs" {
  for_each = local.lb_log_regions

  bucket = aws_s3_bucket.lb_logs[each.key].id
  policy = data.aws_iam_policy_document.lb_logs[each.key].json

  provider = aws.regions[each.key]

  depends_on = [aws_s3_bucket_public_access_block.lb_logs]
}
