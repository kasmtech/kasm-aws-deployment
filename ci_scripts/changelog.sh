#!/bin/bash

set -euo pipefail

RED='\033[0;31m'
NC='\033[0m'

error() {
  echo -e "${RED}ERROR: $1${NC}" >&2
}

usage() {
  cat << EOF
Usage: $0 (--validate | --latest-version | --versions | --version VERSION) [--file CHANGELOG_FILE]

Modes (exactly one required):
  --validate          Validate the changelog format relied on by the release automation:
                      first line is '# Changelog'; every '## ' heading is exactly
                      '## <major>.<minor>.<patch>-<revision>' (e.g. '## 1.19.0-4');
                      version headings are unique; the newest version is topmost;
                      every version section has content
  --latest-version    Print the topmost version
  --versions          Print every version, topmost first (one per line)
  --version VERSION   Print the body of that version's section (used as release notes)

Optional parameters:
  --file              Changelog to read (default: CHANGELOG.md)

Exit codes: 0 success, 1 usage error, 2 invalid changelog, 3 version not found
EOF
  exit 1
}

changelog_file="CHANGELOG.md"
modes=()
version=""

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --validate)
      modes+=("validate")
      shift 1
      ;;
    --latest-version)
      modes+=("latest-version")
      shift 1
      ;;
    --versions)
      modes+=("versions")
      shift 1
      ;;
    --version)
      [[ "$#" -ge 2 ]] || { error "$1 requires a value"; usage; }
      modes+=("version")
      version="$2"
      shift 2
      ;;
    --file)
      [[ "$#" -ge 2 ]] || { error "$1 requires a value"; usage; }
      changelog_file="$2"
      shift 2
      ;;
    *)
      error "Unknown parameter: $1"
      usage
      ;;
  esac
done

if [[ "${#modes[@]}" -ne 1 ]]; then
  error "Exactly one of --validate, --latest-version, --versions, or --version is required"
  usage
fi
mode="${modes[0]}"

if [[ ! -r "${changelog_file}" ]]; then
  error "Cannot read changelog file '${changelog_file}'"
  exit 1
fi

version_regex='^## [0-9]+\.[0-9]+\.[0-9]+-[0-9]+$'

case "${mode}" in
  validate)
    RETURN_CODE=0

    if [[ "$(head -n 1 "${changelog_file}")" != "# Changelog" ]]; then
      error "First line must be exactly '# Changelog'"
      RETURN_CODE=2
    fi

    # Every level-2 heading must be a strictly formatted version. This also catches
    # trailing whitespace, 'v' prefixes, and pre-release suffixes like '1.19.0-4a'.
    bad_headings="$(grep -E '^## ' "${changelog_file}" | grep -vE "${version_regex}" || true)"
    if [[ -n "${bad_headings}" ]]; then
      error "Malformed version heading(s) — expected '## <major>.<minor>.<patch>-<revision>':"
      echo "${bad_headings}" >&2
      RETURN_CODE=2
    fi

    versions="$(grep -E "${version_regex}" "${changelog_file}" | sed 's/^## //' || true)"
    if [[ -z "${versions}" ]]; then
      error "No version sections found (expected at least one '## <version>' heading)"
      exit 2
    fi

    duplicates="$(echo "${versions}" | sort | uniq -d)"
    if [[ -n "${duplicates}" ]]; then
      error "Duplicate version heading(s):"
      echo "${duplicates}" >&2
      RETURN_CODE=2
    fi

    # The release job tags whatever version is on top, so the newest must be first.
    top_version="$(echo "${versions}" | head -n 1)"
    newest_version="$(echo "${versions}" | sort -V | tail -n 1)"
    if [[ "${top_version}" != "${newest_version}" ]]; then
      error "Topmost version is '${top_version}' but the newest version present is '${newest_version}' — new sections must be added to the top"
      RETURN_CODE=2
    fi

    empty_sections="$(awk '
      /^## / { if (in_section && !content) print version; version = substr($0, 4); in_section = 1; content = 0; next }
      in_section && NF > 0 { content = 1 }
      END { if (in_section && !content) print version }
    ' "${changelog_file}")"
    if [[ -n "${empty_sections}" ]]; then
      error "Version section(s) with no content:"
      echo "${empty_sections}" >&2
      RETURN_CODE=2
    fi

    if [[ "${RETURN_CODE}" -eq 0 ]]; then
      echo "Changelog '${changelog_file}' is valid (topmost version: ${top_version})"
    fi
    exit "${RETURN_CODE}"
    ;;

  latest-version)
    first_heading="$(grep -m 1 '^## ' "${changelog_file}" || true)"
    if [[ -z "${first_heading}" ]]; then
      error "No version headings found in '${changelog_file}'"
      exit 3
    fi
    if [[ ! "${first_heading}" =~ ${version_regex} ]]; then
      error "Topmost heading '${first_heading}' is malformed — run with --validate for details"
      exit 2
    fi
    echo "${first_heading#"## "}"
    ;;

  versions)
    versions="$(grep -E "${version_regex}" "${changelog_file}" | sed 's/^## //' || true)"
    if [[ -z "${versions}" ]]; then
      error "No version headings found in '${changelog_file}'"
      exit 3
    fi
    echo "${versions}"
    ;;

  version)
    if [[ ! "## ${version}" =~ ${version_regex} ]]; then
      error "Version '${version}' does not match <major>.<minor>.<patch>-<revision>"
      exit 1
    fi
    if ! awk -v ver="${version}" '
      /^## / { in_section = ($0 == "## " ver); if (in_section) found = 1; next }
      in_section
      END { exit !found }
    ' "${changelog_file}"; then
      error "Version '${version}' not found in '${changelog_file}'"
      exit 3
    fi
    ;;
esac
