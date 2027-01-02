#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Runs the commit-message hooks (Conventional Commits, single line) on every non-merge commit in a
# range, so a contributor who skipped the local hooks is still caught in CI. Reports every bad commit,
# not just the first one. Commits authored by Dependabot are judged on their subject line only:
# GitHub adds attribution trailers to the squash commits of its pull requests.
# Usage: scripts/check-commit-messages.sh BASE HEAD
set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIRECTORY}/../lib/common.sh"

REPOSITORY_ROOT="$(cd "${SCRIPT_DIRECTORY}/.." && pwd)"
readonly REPOSITORY_ROOT
readonly SHORT_HASH_LENGTH=7
readonly DEPENDABOT_AUTHOR="dependabot[bot]"

base="${1:-}"
head="${2:-}"
if [[ -z "$base" || -z "$head" ]]; then
  print_error "Usage: check-commit-messages.sh BASE HEAD"
  exit 1
fi

cd "$REPOSITORY_ROOT"
message_directory="$(mktemp -d)"
trap 'rm -rf "${message_directory:?}"' EXIT
message_file="${message_directory}/message"

checked=0
failed=0
while IFS= read -r commit; do
  checked=$((checked + 1))
  message_format="%B"
  [[ "$(git log -1 --format=%an "$commit")" == "$DEPENDABOT_AUTHOR" ]] && message_format="%s"
  git log -1 --format="$message_format" "$commit" >"$message_file"
  print_step "Checking ${commit:0:SHORT_HASH_LENGTH}: $(git log -1 --format=%s "$commit")"
  if ! pre-commit run --hook-stage commit-msg --commit-msg-filename "$message_file"; then
    failed=$((failed + 1))
  fi
done < <(git rev-list --no-merges "${base}..${head}")

if ((failed > 0)); then
  print_error "${failed} of ${checked} commit message(s) break the rules."
  exit 1
fi
print_step "${checked} commit message(s) checked, all good"
