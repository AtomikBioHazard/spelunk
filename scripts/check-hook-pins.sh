#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Checks that every external hook in .pre-commit-config.yaml is pinned by a full commit SHA with a
# "# frozen: <tag>" comment, and that the tag still points at that commit. The SHA is what runs and
# the comment is what a reviewer reads, so a pin whose comment lies, or whose tag was moved upstream,
# must fail. Needs network access to the hook repositories.
# Usage: scripts/check-hook-pins.sh [CONFIG-FILE]
set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIRECTORY}/../lib/common.sh"

REPOSITORY_ROOT="$(cd "${SCRIPT_DIRECTORY}/.." && pwd)"
readonly REPOSITORY_ROOT
readonly COMMIT_SHA_PATTERN='^[0-9a-f]{40}$'

config_file="${1:-${REPOSITORY_ROOT}/.pre-commit-config.yaml}"

if [[ ! -r "$config_file" ]]; then
  print_error "Cannot read the hook configuration: ${config_file}"
  exit 1
fi

# Prints "repository<TAB>rev<TAB>frozen tag" for every hook repository that has a rev.
# Local hooks have no rev and are skipped.
list_hook_pins() {
  awk '
    /^[ \t]*- repo:/ { repository = $3; next }
    /^[ \t]+rev:/ && repository != "" {
      tag = ""
      if (index($0, "# frozen:") > 0) {
        tag = $0
        sub(/.*# frozen:[ \t]*/, "", tag)
        sub(/[ \t]+$/, "", tag)
      }
      print repository "\t" $2 "\t" tag
      repository = ""
    }
  ' "$1"
}

# Prints the commit a tag points at. An annotated tag is listed twice: the tag object, then the
# commit it points at (the ^{} line), and the commit is the one that counts.
resolve_tag_commit() {
  local repository="$1" tag="$2" refs peeled plain
  refs="$(git ls-remote "$repository" "refs/tags/${tag}" "refs/tags/${tag}^{}")" || return 1
  peeled="$(awk -v ref="refs/tags/${tag}^{}" '$2 == ref { print $1 }' <<<"$refs")"
  plain="$(awk -v ref="refs/tags/${tag}" '$2 == ref { print $1 }' <<<"$refs")"
  printf '%s' "${peeled:-$plain}"
}

report_problem() {
  print_error "$1"
  problems=$((problems + 1))
}

checked=0
problems=0
while IFS=$'\t' read -r repository revision tag; do
  checked=$((checked + 1))
  if [[ ! "$revision" =~ $COMMIT_SHA_PATTERN ]]; then
    report_problem "${repository}: rev '${revision}' is not a full commit SHA."
    continue
  fi
  if [[ -z "$tag" ]]; then
    report_problem "${repository}: the pin has no '# frozen: <tag>' comment."
    continue
  fi
  upstream="$(resolve_tag_commit "$repository" "$tag" || true)"
  if [[ -z "$upstream" ]]; then
    report_problem "${repository}: tag ${tag} was not found (or the repository is unreachable)."
  elif [[ "$upstream" != "$revision" ]]; then
    report_problem "${repository}: tag ${tag} points at ${upstream}, but the pin is ${revision}."
  fi
done < <(list_hook_pins "$config_file")

if ((checked == 0)); then
  print_error "No hook repositories found in ${config_file}."
  exit 1
fi
if ((problems > 0)); then
  print_error "${problems} hook pin problem(s) in ${config_file}."
  exit 1
fi
print_step "${checked} hook pin(s) verified"
