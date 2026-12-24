terraform {
  required_version = "~> 1.0"
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 6.0"
      configuration_aliases = [aws.webapp, aws.cpx, aws.proxy, aws.route53, aws.public_dns]
    }
  }
}
