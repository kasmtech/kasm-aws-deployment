# kasm-aws-deployment

OpenTofu module that deploys [Kasm Workspaces](https://kasmweb.com) on AWS: a VPC per
region, public and private Application Load Balancers (optionally behind AWS WAF), a
Kasm database (Aurora PostgreSQL Global Database or a single EC2 instance), webapp
autoscaling groups, optional connection proxies, Route 53 records and ACM certificates,
and the IAM, Secrets Manager and autoscale configuration Kasm needs to scale agents.

## Requirements

- OpenTofu `~> 1.11`
- AWS provider `~> 6.0`
- An S3 bucket for OpenTofu state
- An S3 bucket for DB backups and the generated DB preseed (`db_backup_bucket_name` in
  `db_backup_bucket_region`, both required); the module grants access to it but does not
  create it
- Either a Route 53 hosted zone for the Kasm domain or a parent zone to delegate from
  (`create_route53_zone` / `parent_dns_zone_name`)

## Usage

This repository can be deployed on its own as a root module, or called as a module
from your own configuration.

### Standalone

Clone the repository, copy the example inputs and fill them in:

```bash
cp terraform.tfvars.example terraform.tfvars
tofu init
tofu plan
tofu apply
```

`terraform.tfvars.example` lists the required inputs and the common optional ones;
everything else has a working default. State goes to the S3 backend configured from
`backend_bucket` / `backend_bucket_region`, under `aws/<customer_name>/terraform.tfstate`.
Passwords left empty are generated (`generate_passwords = true`), and the DB preseed is
uploaded to `db_backup_bucket_name` for the database to pick up on first boot.

### As a module

```hcl
module "kasm" {
  source = "<registry or git source for this module>"

  customer_name                = "example"
  kasm_domain_name             = "kasm.example.com"
  primary_region               = "us-east-1"
  secondary_regions            = []
  backend_bucket               = "example-tofu-state"
  db_backup_bucket_name        = "example-kasm-db-backups"
  db_backup_bucket_region      = "us-east-1"
  number_of_availability_zones = 3
  deploy_waf                   = true
  waf_default_action           = "inspect"
  waf_bypass_ips               = ["198.51.100.10/32"]
}
```

See `variables.tf` for every input and its default, and `outputs.tf` for what the module
returns (load balancer and target group identifiers, generated credentials, the rendered
DB preseed, and the autoscale configuration). The `backend "s3"` block only applies when
this repository is the root module; a calling configuration uses its own backend.

## Credentials

With `generate_passwords = true` (default) the module generates the Kasm passwords and
tokens and stores them in AWS Secrets Manager in the primary region. Every instance reads
the credentials it needs from there at boot with its instance role; none is passed through
user data. Credential outputs are marked sensitive; OpenTofu state contains them, so keep
state encrypted and access-restricted.

## Customising instance bootstrap

Each role's userdata is rendered with `templatefile()` from `userdata_dir` (defaults to
the scripts bundled in `userdata/`). To supply your own scripts:

- `userdata_dir` and the `*_userdata_file` inputs select the scripts.
- `userdata_template_vars` adds template variables your scripts need that this module
  does not define.
- `kasminit_secret_arns` / `kasminit_kms_key_arns` let the instance roles read additional
  Secrets Manager secrets at boot. The deployment's own system-credentials secret is
  always readable.

## DB preseed

With `generate_db_preseed = true` (default) the module renders a set of overrides for the
Kasm `default_properties.yaml` seed: admin groups and users, the Kasm zones, and a Docker
Agent autoscale config with its AWS VM provider config per zone. It uploads the overrides
and `merge_preseed.py` to `s3://<db_backup_bucket_name>/aws/<customer>/`. At first boot the
database host verifies both files and merges the overrides over the seed shipped in the
Kasm release, so the seed always matches the installed version. See
[modules/preseed](./modules/preseed/).

Set `upload_db_preseed = false` if your configuration stores the two files elsewhere; their
content and keys are available from the `db_preseed_*` outputs. Extra Kasm API accounts can
be seeded through `api_preseeds`; a password is generated for each and returned in the
`api_credentials` output.

The overrides hold the autoscale IAM user's access key and the agent SSH private key.
Both objects are written with SSE-KMS (`db_preseed_kms_key_arn`, default the account's
`aws/s3` key) and stay in the bucket, because the database host reads them again when it
is rebuilt; the host's bucket permissions are limited to the deployment's own
`aws/<customer>/` prefix, so a bucket shared between deployments is safe.

The preseed is read only when the database is first initialised. Later changes to these
inputs do not reach a running Kasm deployment.

## Volume snapshots

The module creates no snapshot policy. The database and ClickHouse data volumes carry the
tag `kasm_backup_policy = kasm_db`, so that one policy per account and Region (Amazon Data
Lifecycle Manager or AWS Backup) can select them.

## Releases

Releases are cut **from the `main` branch** and are driven entirely by
[CHANGELOG.md](./CHANGELOG.md):

1. In your MR, add a new `## <kasm_version>-<revision>` section (e.g. `## 1.19.0-4`) to the
   **top** of `CHANGELOG.md` describing the changes. The `changelog-check` CI job validates
   the format on any MR that touches the changelog
   ([changelog.sh](./ci_scripts/changelog.sh)).
2. On merge to `main`, the `tag-release` CI job ([tag_release.sh](./ci_scripts/tag_release.sh))
   creates, for every changelog version that has no tag yet, the git tag at the merge commit plus
   a GitLab release whose notes are that changelog section.
3. Each new tag starts its own tag pipeline, where the `publish_module` job publishes that
   version to the GitLab Terraform Module Registry
   ([publish_module.sh](./ci_scripts/publish_module.sh)). A tag pushed by hand is published
   the same way.

Merges that touch `CHANGELOG.md` without adding a new version are a no-op. Version headings
must be exactly `<major>.<minor>.<patch>-<revision>`, where the first three components track the
Kasm Workspaces version being deployed, and the topmost heading must be the newest version
present. The tooling treats *any* line starting with `##` plus a space as a version heading,
so avoid such lines in changelog entries.

The tag/release is created with the CI job token, which acts with the permissions of the user
whose merge triggered the pipeline — with protected tags configured for `*.*.*-*`, that user
must be allowed to create protected tags.
