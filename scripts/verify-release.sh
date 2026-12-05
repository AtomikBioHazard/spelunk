#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Decides whether a tag may be released. A release must be a plain vX.Y.Z tag whose version matches
# the VERSION file, whose changelog has a dated section with entries, and whose commit is on main.
# Run by the release workflow before anything is built or published.
# Usage: scripts/verify-release.sh vX.Y.Z
set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIRECTORY}/../lib/common.sh"

REPOSITORY_ROOT="$(cd "${SCRIPT_DIRECTORY}/.." && pwd)"
readonly REPOSITORY_ROOT
readonly TAG_PATTERN='^v[0-9]+\.[0-9]+\.[0-9]+$'
readonly MAIN_BRANCH_REF="refs/remotes/origin/main"

tag="${1:-}"

if [[ ! "$tag" =~ $TAG_PATTERN ]]; then
  print_error "'${tag}' is not a release tag. Release tags look like v1.2.3."
  exit 1
fi
version="${tag#v}"

file_version="$(tr -d '[:space:]' <"${REPOSITORY_ROOT}/VERSION")"
if [[ "$file_version" != "$version" ]]; then
  print_error "Tag ${tag} does not match the VERSION file (${file_version})."
  exit 1
fi

"${SCRIPT_DIRECTORY}/release-notes.sh" "$version" >/dev/null

if ! tagged_commit="$(git -C "$REPOSITORY_ROOT" rev-parse --verify --quiet "${tag}^{commit}")"; then
  print_error "Tag ${tag} does not exist in this repository."
  exit 1
fi
if ! git -C "$REPOSITORY_ROOT" rev-parse --verify --quiet "$MAIN_BRANCH_REF" >/dev/null; then
  print_error "${MAIN_BRANCH_REF} is not available. Fetch the full history (fetch-depth: 0) before verifying."
  exit 1
fi
if ! git -C "$REPOSITORY_ROOT" merge-base --is-ancestor "$tagged_commit" "$MAIN_BRANCH_REF"; then
  print_error "Tag ${tag} points at a commit that is not on main. Releases are only built from main."
  exit 1
fi

print_step "Release ${tag} is allowed"
