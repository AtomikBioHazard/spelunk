#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# One-time repository setup, safe to run again (see docs/RELEASING.md):
#   - develop, qa and main require a pull request and the checks listed in .github/required-checks.txt;
#   - release tags (v*) become immutable: they cannot be moved or deleted.
# Needs the gh CLI, authenticated as an administrator of the repository.
# A required check that no workflow job reports would block every merge, so the names in
# .github/required-checks.txt must stay equal to the job ids of the workflows (a test enforces it).
set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIRECTORY}/../lib/common.sh"

readonly REQUIRED_CHECKS_FILE="${SCRIPT_DIRECTORY}/../.github/required-checks.txt"
readonly PROTECTED_BRANCHES=(develop qa main)
readonly TAG_RULESET_NAME="immutable-release-tags"
readonly RELEASE_TAG_REF_PATTERN="refs/tags/v*"
readonly REPOSITORY_PATTERN='^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'
readonly CHECK_NAME_PATTERN='^[A-Za-z0-9_-]+$'
# A pull request is required, an approval is not: the maintainer works alone and nobody else could give it.
readonly REQUIRED_APPROVALS=0
# A branch need not be up to date with its base before merging, so several pull requests can be merged
# one after the other without updating and re-running each of them.
readonly REQUIRE_UP_TO_DATE_BRANCH=false

is_dry_run=false
repository=""
required_checks=()

declare -A -r BOOLEAN_FLAGS=(
  ["--dry-run"]=is_dry_run
)
declare -A -r VALUE_FLAGS=(
  ["--repository"]=repository
)

print_usage() {
  cat <<'USAGE'
Usage: protect-branches.sh [--repository OWNER/NAME] [--dry-run] [--help]

Protects develop, qa and main (pull request and the required checks, also for administrators, no
force pushes, no deletion) and makes the release tags (v*) immutable.

  --repository OWNER/NAME  the repository to change (default: the one of the current clone)
  --dry-run                show what would be sent to GitHub and change nothing
  --help                   show this help
USAGE
}

parse_arguments() {
  local argument
  while (($# > 0)); do
    argument="$1"
    shift
    if [[ "$argument" == "--help" ]]; then
      print_usage
      exit 0
    fi
    if [[ -n "$argument" && -n "${BOOLEAN_FLAGS[$argument]:-}" ]]; then
      printf -v "${BOOLEAN_FLAGS[$argument]}" '%s' true
      continue
    fi
    if [[ -z "$argument" || -z "${VALUE_FLAGS[$argument]:-}" ]]; then
      print_error "Unknown option: ${argument}"
      print_usage >&2
      exit 1
    fi
    if (($# == 0)); then
      print_error "${argument} needs a value, for example ${argument} OWNER/NAME"
      exit 1
    fi
    printf -v "${VALUE_FLAGS[$argument]}" '%s' "$1"
    shift
  done
}

verify_gh_is_installed() {
  if ! command -v gh >/dev/null; then
    print_error "The gh CLI is not installed. Run: sudo apt install gh && gh auth login (see docs/PREREQUISITES.md)"
    exit 1
  fi
}

read_required_checks() {
  local check
  if [[ ! -r "$REQUIRED_CHECKS_FILE" ]]; then
    print_error "Cannot read the list of required checks: ${REQUIRED_CHECKS_FILE}"
    return 1
  fi
  while IFS= read -r check || [[ -n "$check" ]]; do
    if [[ ! "$check" =~ $CHECK_NAME_PATTERN ]]; then
      print_error "Invalid check name '${check}' in ${REQUIRED_CHECKS_FILE}"
      return 1
    fi
    required_checks+=("$check")
  done <"$REQUIRED_CHECKS_FILE"
  if ((${#required_checks[@]} == 0)); then
    print_error "The list of required checks is empty: ${REQUIRED_CHECKS_FILE}"
    return 1
  fi
}

resolve_repository() {
  if [[ -z "$repository" ]]; then
    if ! repository="$(gh repo view --json nameWithOwner --jq '.nameWithOwner')"; then
      print_error "Could not tell which repository this is. Run the script inside the clone, or pass --repository OWNER/NAME."
      return 1
    fi
  fi
  if [[ ! "$repository" =~ $REPOSITORY_PATTERN ]]; then
    print_error "Invalid repository '${repository}'. Use OWNER/NAME."
    return 1
  fi
}

build_contexts_json() {
  local contexts
  contexts="$(printf '"%s",' "${required_checks[@]}")"
  printf '[%s]' "${contexts%,}"
}

branch_protection_body() {
  cat <<JSON
{
  "required_status_checks": { "strict": ${REQUIRE_UP_TO_DATE_BRANCH}, "contexts": $(build_contexts_json) },
  "enforce_admins": true,
  "required_pull_request_reviews": { "required_approving_review_count": ${REQUIRED_APPROVALS} },
  "restrictions": null,
  "required_linear_history": false,
  "allow_force_pushes": false,
  "allow_deletions": false
}
JSON
}

tag_ruleset_body() {
  cat <<JSON
{
  "name": "${TAG_RULESET_NAME}",
  "target": "tag",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["${RELEASE_TAG_REF_PATTERN}"], "exclude": [] } },
  "rules": [{ "type": "update" }, { "type": "deletion" }, { "type": "non_fast_forward" }]
}
JSON
}

# Sends the JSON document on stdin to GitHub, or only shows it with --dry-run.
send_to_github() {
  local method="$1" endpoint="$2" description="$3"
  if [[ "$is_dry_run" == true ]]; then
    print_step "[dry run] ${description}: ${method} ${endpoint}"
    cat
    return 0
  fi
  if ! gh api --method "$method" "$endpoint" --input - >/dev/null; then
    print_error "GitHub refused to ${description} in ${repository}. Check that you are an administrator of it."
    return 1
  fi
  print_step "Done: ${description}"
}

protect_branch() {
  local branch="$1"
  branch_protection_body | send_to_github PUT "repos/${repository}/branches/${branch}/protection" "protect ${branch}"
}

# Reading the rulesets changes nothing, so it also runs with --dry-run.
find_tag_ruleset_id() {
  if ! gh api "repos/${repository}/rulesets" --jq ".[] | select(.name == \"${TAG_RULESET_NAME}\") | .id"; then
    print_error "Could not list the rulesets of ${repository}."
    return 1
  fi
}

apply_tag_ruleset() {
  local existing_id
  existing_id="$(find_tag_ruleset_id)"
  if [[ -n "$existing_id" ]]; then
    tag_ruleset_body | send_to_github PUT "repos/${repository}/rulesets/${existing_id}" "update the ${TAG_RULESET_NAME} ruleset"
    return 0
  fi
  tag_ruleset_body | send_to_github POST "repos/${repository}/rulesets" "create the ${TAG_RULESET_NAME} ruleset"
}

print_summary() {
  if [[ "$is_dry_run" == true ]]; then
    print_step "Dry run finished: nothing was changed in ${repository}"
    return 0
  fi
  print_step "Protected ${PROTECTED_BRANCHES[*]} in ${repository}. Required checks: ${required_checks[*]}"
}

main() {
  local branch
  parse_arguments "$@"
  verify_gh_is_installed
  read_required_checks
  resolve_repository
  for branch in "${PROTECTED_BRANCHES[@]}"; do
    protect_branch "$branch"
  done
  apply_tag_ruleset
  print_summary
}

main "$@"
