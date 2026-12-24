resource "aws_acm_certificate" "cert" {
  domain_name               = var.domain_name
  subject_alternative_names = var.subject_alternative_names
  validation_method         = "DNS"
  key_algorithm             = var.key_algorithm

  lifecycle {
    create_before_destroy = true
    ## A deployed certificate keeps its key; a new algorithm only applies to new
    ## certificates, or to one replaced on purpose (-replace)
    ignore_changes = [key_algorithm]
  }

  provider = aws.cert
}

resource "aws_route53_record" "cert_validations" {
  for_each = {
    for dvo in aws_acm_certificate.cert.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = var.zone_id

  provider = aws.dns
}

## Wait until the certificate is issued so listeners never get a pending one
resource "aws_acm_certificate_validation" "cert" {
  certificate_arn         = aws_acm_certificate.cert.arn
  validation_record_fqdns = [for record in aws_route53_record.cert_validations : record.fqdn]

  provider = aws.cert
}
