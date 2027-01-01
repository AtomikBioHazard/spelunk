#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Scans the full git history of a repository for secrets with the pinned gitleaks image. The image
# comes from tools/gitleaks/Dockerfile, which Dependabot keeps current; it must be pinned by tag
# and digest, so what runs cannot change under us. Needs Docker. The Secrets workflow runs this
# script, and so can you: the scan is the same.
# Usage: scripts/run-gitleaks.sh [REPOSITORY-DIRECTORY]   (default: this repository)
set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIRECTORY}/../lib/common.sh"

REPOSITORY_ROOT="$(cd "${SCRIPT_DIRECTORY}/.." && pwd)"
readonly REPOSITORY_ROOT
readonly IMAGE_MANIFEST="${REPOSITORY_ROOT}/tools/gitleaks/Dockerfile"
readonly PINNED_IMAGE_PATTERN='^[^@[:space:]]+:[^@[:space:]]+@sha256:[0-9a-f]{64}$'
readonly MOUNT_POINT="/repo"

scan_directory="${1:-$REPOSITORY_ROOT}"

if [[ ! -r "$IMAGE_MANIFEST" ]]; then
  print_error "Cannot read the gitleaks image manifest: ${IMAGE_MANIFEST}"
  exit 1
fi

from_lines="$(awk '$1 == "FROM" { print $2 }' "$IMAGE_MANIFEST")"
if [[ -z "$from_lines" || "$from_lines" == *$'\n'* ]]; then
  print_error "${IMAGE_MANIFEST} must contain exactly one FROM line."
  exit 1
fi
image="$from_lines"
if [[ ! "$image" =~ $PINNED_IMAGE_PATTERN ]]; then
  print_error "The gitleaks image '${image}' must be pinned by tag and digest (name:tag@sha256:...)."
  exit 1
fi

if ! command -v docker >/dev/null; then
  print_error "Docker is required to run the gitleaks scan."
  exit 1
fi
if [[ ! -d "${scan_directory}/.git" ]]; then
  print_error "${scan_directory} is not a git repository."
  exit 1
fi

print_step "Scanning the full history of ${scan_directory} with ${image}"
docker run --rm --volume "${scan_directory}:${MOUNT_POINT}:ro" "$image" git --redact --no-banner --log-opts="--all" "$MOUNT_POINT"
