## Bastion host: the SSH entry point to the deployment. It sits in a public load balancer
## subnet of the primary region and reads the management and agent private keys from
## Secrets Manager at boot.

locals {
  bastion_ssh_key_name = "${local.standard_customer_name}-bastion"
  sm_ssh_keys_arn      = module.aws_sm_ssh_keys["${local.standard_customer_name}/ssh-keys"].secret_arn

  bastion_userdata = base64gzip(templatefile("${local.userdata_dir}/${var.bastion_userdata_file}", merge(var.userdata_template_vars, {
    CUSTOMER_ENV       = var.kasm_domain_name
    CUSTOMER_NAME      = local.standard_customer_name
    DEPLOYMENT_TYPE    = var.deployment_type
    DOCKER_LOGIN       = tostring(var.docker_login)
    IMAGE_TYPE         = var.image_type
    KASM_DOWNLOAD_URL  = var.kasm_download_url
    KASM_STIG_OVERRIDE = var.kasm_stig_url
    KASM_VERSION       = var.kasm_version
    MGMT_SSH_KEY_NAME  = var.mgmt_ssh_key
    SM_REGION          = var.primary_region
    SM_SSH_KEYS_ID     = local.sm_ssh_keys_arn
  })))
}

## Secrets a bastion may read at boot: the SSH keys it holds, plus any extra secrets and
## KMS keys a wrapper's userdata needs. It gets no access to the system credentials.
data "aws_iam_policy_document" "bastion" {
  count = var.deploy_bastion ? 1 : 0

  statement {
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = concat([local.sm_ssh_keys_arn], var.kasminit_secret_arns)
  }

  dynamic "statement" {
    for_each = length(var.kasminit_kms_key_arns) > 0 ? [1] : []
    content {
      effect    = "Allow"
      actions   = ["kms:Decrypt"]
      resources = var.kasminit_kms_key_arns
    }
  }

  provider = aws.regions[var.primary_region]
}

resource "aws_iam_policy" "bastion" {
  count = var.deploy_bastion ? 1 : 0

  name        = "${local.standard_customer_name}-bastion-policy"
  description = "Read the deployment SSH keys at bastion boot"
  policy      = data.aws_iam_policy_document.bastion[0].json

  provider = aws.regions[var.primary_region]
}

module "bastion_role" {
  source = "./modules/iam_role"
  count  = var.deploy_bastion ? 1 : 0

  role_name = "${local.resource_name_prefix}-bastion-role"
  policy_arns = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    bastion                      = aws_iam_policy.bastion[0].arn
  }

  providers = {
    aws = aws.regions[var.primary_region]
  }
}

module "bastion_key_pair" {
  source = "./modules/key_pairs"
  count  = var.deploy_bastion ? 1 : 0

  key_name       = local.bastion_ssh_key_name
  upload_key     = true
  ssh_public_key = trimspace(module.ssh_keys["bastion"].ssh_key_info["public_key"])

  providers = {
    aws = aws.regions[var.primary_region]
  }
}

module "bastion_instance" {
  source = "./modules/instance"
  count  = var.deploy_bastion ? 1 : 0

  ami_id                = local.ami_ids[var.primary_region][local.tier_architecture["bastion"]]
  attach_block_device   = false
  instance_profile_name = module.bastion_role[0].instance_profile_name
  instance_type         = var.bastion_instance_type
  is_public             = true
  kasm_role             = "bastion"
  metadata              = { tokens = "required" }
  name                  = "${local.standard_customer_name}-bastion"
  security_group_ids    = [module.vpc[var.primary_region].security_group_ids["bastion-security-group"]]
  ssh_key_name          = module.bastion_key_pair[0].key_name
  subnet_id             = local.public_lb_subnet_ids[var.primary_region][0]
  user_data             = local.bastion_userdata

  providers = {
    aws = aws.regions[var.primary_region]
  }
}
