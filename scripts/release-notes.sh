#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Prints the CHANGELOG.md section of one release, for the GitHub Release notes. Fails unless the
# changelog has a dated section with entries for that version, so a release can never be published
# with the Unreleased notes or with empty notes.
# Usage: scripts/release-notes.sh X.Y.Z [CHANGELOG-FILE]
set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIRECTORY}/../lib/common.sh"

REPOSITORY_ROOT="$(cd "${SCRIPT_DIRECTORY}/.." && pwd)"
readonly REPOSITORY_ROOT
readonly DATE_PATTERN='[0-9]{4}-[0-9]{2}-[0-9]{2}'

version="${1:-}"
changelog_file="${2:-${REPOSITORY_ROOT}/CHANGELOG.md}"

if ! is_semver "$version"; then
  print_error "Usage: release-notes.sh X.Y.Z [CHANGELOG-FILE] (got '${version}')"
  exit 1
fi
if [[ ! -r "$changelog_file" ]]; then
  print_error "Cannot read the changelog: ${changelog_file}"
  exit 1
fi

escaped_version="${version//./\\.}"
if ! grep -Eq "^## \[${escaped_version}\] - ${DATE_PATTERN}\$" "$changelog_file"; then
  print_error "${changelog_file} has no dated section '## [${version}] - YYYY-MM-DD'."
  exit 1
fi

notes="$(awk -v marker="## [${version}]" '
  index($0, marker) == 1 { in_section = 1; next }
  in_section && /^## / { exit }
  in_section && /^[ \t]*$/ { if (started) blanks = blanks "\n"; next }
  in_section { printf "%s%s\n", blanks, $0; blanks = ""; started = 1 }
' "$changelog_file")"

if [[ -z "$notes" ]]; then
  print_error "The section for ${version} in ${changelog_file} has no entries."
  exit 1
fi
printf '%s\n' "$notes"
