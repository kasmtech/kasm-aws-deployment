#!/bin/bash

# Publishes one version of this module to the GitLab Terraform Module Registry.
# Run by the publish_module CI job on version tags (see .gitlab-ci.yml). The
# package is built with git archive, so only tracked files ship (never local
# state, tfvars or provider caches from the build directory).
#
# Usage: publish_module.sh VERSION
#
# Required environment (provided by GitLab CI):
#   CI_JOB_TOKEN, CI_API_V4_URL, CI_PROJECT_ID, CI_COMMIT_SHA
#
# Exit codes: 0 published, 1 usage/environment error, 4 upload failed

set -euo pipefail
IFS=$'\n\t'

MODULE_NAME="kasm-aws-deployment"
MODULE_SYSTEM="aws"

RED='\033[0;31m'
NC='\033[0m'

error() {
  echo -e "${RED}[$(date -u +'%Y-%m-%dT%H:%M:%SZ')] ERROR: $1${NC}" >&2
}

log() {
  echo "[$(date -u +'%Y-%m-%dT%H:%M:%SZ')] $1"
}

if [[ "$#" -ne 1 ]]; then
  error "Usage: $0 VERSION"
  exit 1
fi
VERSION="$1"

# Same tags the publish_module job rule accepts, limited to characters safe in a URL path
if [[ ! "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+[A-Za-z0-9.+-]*$ ]]; then
  error "Version '${VERSION}' does not start with <major>.<minor>.<patch>"
  exit 1
fi

for required_var in CI_JOB_TOKEN CI_API_V4_URL CI_PROJECT_ID CI_COMMIT_SHA; do
  if [[ -z "${!required_var:-}" ]]; then
    error "${required_var} must be set (this script is intended to run in GitLab CI)"
    exit 1
  fi
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

# Keep the job token out of the process command line.
printf 'JOB-TOKEN: %s\n' "${CI_JOB_TOKEN}" > "${TMP_DIR}/headers"

PACKAGE="${TMP_DIR}/${MODULE_NAME}-${MODULE_SYSTEM}-${VERSION}.tgz"
git archive --format=tar.gz --output="${PACKAGE}" "${CI_COMMIT_SHA}"

log "Publishing ${MODULE_NAME}/${MODULE_SYSTEM} ${VERSION} from ${CI_COMMIT_SHA}"
HTTP_STATUS="$(curl --silent --show-error --location \
  --output "${TMP_DIR}/response.json" \
  --write-out '%{http_code}' \
  --header "@${TMP_DIR}/headers" \
  --upload-file "${PACKAGE}" \
  "${CI_API_V4_URL}/projects/${CI_PROJECT_ID}/packages/terraform/modules/${MODULE_NAME}/${MODULE_SYSTEM}/${VERSION}/file")"

if [[ ! "${HTTP_STATUS}" =~ ^2 ]]; then
  error "Publishing '${VERSION}' failed (HTTP ${HTTP_STATUS}): $(cat "${TMP_DIR}/response.json")"
  exit 4
fi

log "Published ${MODULE_NAME}/${MODULE_SYSTEM} ${VERSION}"
