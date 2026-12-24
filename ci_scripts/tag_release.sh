#!/bin/bash

# Creates the git tag + GitLab release for every CHANGELOG.md version that has
# no tag yet, so one merge can release the same change on more than one Kasm
# line (one section per line, newest on top). Run by the tag-release CI job on
# pushes to main (see .gitlab-ci.yml); takes no arguments and is a no-op
# when every version is already tagged.
#
# Required environment (provided by GitLab CI):
#   CI_JOB_TOKEN, CI_API_V4_URL, CI_PROJECT_ID, CI_COMMIT_SHA
#
# Exit codes: 0 released or no-op, 1 usage/environment error,
#             2 invalid changelog, 3 version not found, 4 release API call failed

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

RED='\033[0;31m'
NC='\033[0m'

error() {
  echo -e "${RED}[$(date -u +'%Y-%m-%dT%H:%M:%SZ')] ERROR: $1${NC}" >&2
}

log() {
  echo "[$(date -u +'%Y-%m-%dT%H:%M:%SZ')] $1"
}

if [[ "$#" -gt 0 ]]; then
  error "Unexpected parameter: $1 (this script takes no arguments)"
  exit 1
fi

for required_var in CI_JOB_TOKEN CI_API_V4_URL CI_PROJECT_ID CI_COMMIT_SHA; do
  if [[ -z "${!required_var:-}" ]]; then
    error "${required_var} must be set (this script is intended to run in GitLab CI)"
    exit 1
  fi
done

"${SCRIPT_DIR}/changelog.sh" --validate

# Branch pipelines clone without tags, so fetch them before checking. Failing the
# fetch fails the job: without the check we could attach a release to an old tag.
git fetch --tags --quiet origin

mapfile -t UNTAGGED < <("${SCRIPT_DIR}/changelog.sh" --versions | while read -r version; do
  git rev-parse -q --verify "refs/tags/${version}" > /dev/null || echo "${version}"
done)
if [[ "${#UNTAGGED[@]}" -eq 0 ]]; then
  log "Every changelog version is already tagged — nothing to release"
  exit 0
fi
log "Untagged changelog version(s): ${UNTAGGED[*]}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

# Keep the job token out of the process command line.
printf 'JOB-TOKEN: %s\n' "${CI_JOB_TOKEN}" > "${TMP_DIR}/headers"

for VERSION in "${UNTAGGED[@]}"; do
  "${SCRIPT_DIR}/changelog.sh" --version "${VERSION}" > "${TMP_DIR}/release_notes.md"

  log "Creating tag and release '${VERSION}' at ${CI_COMMIT_SHA}"
  HTTP_STATUS="$(curl --silent --show-error \
    --output "${TMP_DIR}/response.json" \
    --write-out '%{http_code}' \
    --request POST \
    --header "@${TMP_DIR}/headers" \
    --data-urlencode "tag_name=${VERSION}" \
    --data-urlencode "ref=${CI_COMMIT_SHA}" \
    --data-urlencode "name=${VERSION}" \
    --data-urlencode "description@${TMP_DIR}/release_notes.md" \
    "${CI_API_V4_URL}/projects/${CI_PROJECT_ID}/releases")"

  # 409 = tag/release was created between our tag check and the POST (e.g. two
  # merges in quick succession) — the release exists, so treat it like the no-op path.
  if [[ "${HTTP_STATUS}" == "409" ]]; then
    log "Release '${VERSION}' already exists (created concurrently) — nothing to do"
    continue
  fi
  if [[ "${HTTP_STATUS}" != "201" ]]; then
    error "Release creation failed for '${VERSION}' (HTTP ${HTTP_STATUS}): $(cat "${TMP_DIR}/response.json")"
    exit 4
  fi

  log "Created tag and GitLab release '${VERSION}'"
done
