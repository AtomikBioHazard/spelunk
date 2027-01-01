#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for scripts/protect-branches.sh. The gh CLI is stubbed: the stub records every call and every
# document sent to GitHub, so nothing touches the real repository. The last tests read the real
# workflows: the required checks must stay equal to the job ids that report them.
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

readonly REPOSITORY_UNDER_TEST="owner/repo"
readonly REQUIRED_CHECKS_PATH=".github/required-checks.txt"
readonly WORKFLOWS_DIRECTORY="${REPO_ROOT}/.github/workflows"
readonly JSON_GET="${REPO_ROOT}/tests/lib/json_get.py"

create_sandbox() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  TREE="${SANDBOX}/tree"
  mkdir -p "${SANDBOX}/stubs" "${TREE}/.github"
  cp -R "${REPO_ROOT}/scripts" "${REPO_ROOT}/lib" "${TREE}/"
  cp "${REPO_ROOT}/${REQUIRED_CHECKS_PATH}" "${TREE}/${REQUIRED_CHECKS_PATH}"
  export GH_CALLS="${SANDBOX}/gh-calls"
  export GH_BODIES="${SANDBOX}/bodies"
  mkdir -p "$GH_BODIES"
  write_stub gh <<'STUB'
echo "$*" >> "$GH_CALLS"
case "$1" in
  repo)
    [ -z "${FAKE_REPO_VIEW_FAILS:-}" ] || exit 1
    echo "owner/repo"
    ;;
  api)
    if [ "$2" = "--method" ]; then
      if [ -n "${FAKE_FAIL_ON:-}" ]; then
        case "$4" in *"$FAKE_FAIL_ON"*) exit 1 ;; esac
      fi
      cat > "${GH_BODIES}/$3_$(printf '%s' "$4" | tr '/' '_')"
    else
      [ -z "${FAKE_LIST_FAILS:-}" ] || exit 1
      printf '%s' "${FAKE_RULESET_ID:-}"
    fi
    ;;
esac
STUB
}

run_protection() {
  protection_exit_code=0
  protection_output="$(PATH="${SANDBOX}/stubs:${PATH}" bash "${TREE}/scripts/protect-branches.sh" "$@" 2>&1)" || protection_exit_code=$?
}

run_protection_on_the_repository() { run_protection --repository "$REPOSITORY_UNDER_TEST" "$@"; }

gh_calls() { cat "$GH_CALLS" 2>/dev/null || true; }

# Prints the document sent with the given method to the given endpoint.
body_sent() {
  local file
  file="${GH_BODIES}/$1_$(printf '%s' "$2" | tr '/' '_')"
  assert_file_exists "$file" "a $1 was sent to $2"
  cat "$file"
}

json_value() { python3 -I "$JSON_GET" "$@"; }

# Prints the job ids of a workflow file, one per line.
job_ids_of() {
  awk '
    /^jobs:/ { in_jobs = 1; next }
    /^[^ #]/ { in_jobs = 0 }
    in_jobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { sub(/^  /, ""); sub(/:.*/, ""); print }
  ' "$1"
}

runs_on_pull_requests() { grep -q '^  pull_request:' "$1"; }

test_every_protected_branch_gets_a_protection_rule() {
  create_sandbox
  run_protection_on_the_repository
  assert_equals 0 "$protection_exit_code" "succeeds: ${protection_output}"
  for branch in develop qa main; do
    assert_contains "$(gh_calls)" "api --method PUT repos/owner/repo/branches/${branch}/protection" "protects ${branch}"
  done
}

test_the_protection_requires_the_listed_checks_and_binds_administrators() {
  create_sandbox
  run_protection_on_the_repository
  body="$(body_sent PUT repos/owner/repo/branches/develop/protection)"
  assert_equals '["pre-commit", "shell-tests", "deb", "gitleaks"]' "$(json_value "$body" required_status_checks contexts)" "the required checks"
  assert_equals "False" "$(json_value "$body" required_status_checks strict)" "a branch need not be up to date with its base"
  assert_equals "True" "$(json_value "$body" enforce_admins)" "administrators are bound too"
  assert_equals "False" "$(json_value "$body" allow_force_pushes)" "no force pushes"
  assert_equals "False" "$(json_value "$body" allow_deletions)" "no deletion"
  assert_equals "0" "$(json_value "$body" required_pull_request_reviews required_approving_review_count)" "a pull request, no approval"
}

test_the_required_checks_come_from_the_list_file() {
  create_sandbox
  printf 'alpha\nbeta\n' >"${TREE}/${REQUIRED_CHECKS_PATH}"
  run_protection_on_the_repository
  assert_equals 0 "$protection_exit_code" "succeeds: ${protection_output}"
  body="$(body_sent PUT repos/owner/repo/branches/main/protection)"
  assert_equals '["alpha", "beta"]' "$(json_value "$body" required_status_checks contexts)" "exactly the listed checks"
}

test_the_tag_ruleset_is_created_when_it_does_not_exist() {
  create_sandbox
  run_protection_on_the_repository
  assert_not_contains "$(gh_calls)" "--method PUT repos/owner/repo/rulesets" "nothing to update"
  body="$(body_sent POST repos/owner/repo/rulesets)"
  assert_equals "immutable-release-tags" "$(json_value "$body" name)" "name"
  assert_equals "tag" "$(json_value "$body" target)" "applies to tags"
  assert_equals "active" "$(json_value "$body" enforcement)" "enforced, not just evaluated"
  assert_equals '["refs/tags/v*"]' "$(json_value "$body" conditions ref_name include)" "release tags only"
  assert_equals '[{"type": "update"}, {"type": "deletion"}, {"type": "non_fast_forward"}]' "$(json_value "$body" rules)" "no move, no delete"
}

test_an_existing_tag_ruleset_is_updated_in_place() {
  create_sandbox
  export FAKE_RULESET_ID=77
  run_protection_on_the_repository
  assert_equals 0 "$protection_exit_code" "succeeds: ${protection_output}"
  assert_contains "$(gh_calls)" "api --method PUT repos/owner/repo/rulesets/77" "updates ruleset 77"
  assert_not_contains "$(gh_calls)" "--method POST" "no second ruleset"
}

test_a_dry_run_shows_the_documents_and_changes_nothing() {
  create_sandbox
  run_protection_on_the_repository --dry-run
  assert_equals 0 "$protection_exit_code" "succeeds: ${protection_output}"
  assert_not_contains "$(gh_calls)" "--method" "nothing is sent"
  assert_contains "$protection_output" "[dry run] protect develop: PUT repos/owner/repo/branches/develop/protection" "names the request"
  assert_contains "$protection_output" '"pre-commit"' "shows the checks"
  assert_contains "$protection_output" "[dry run] create the immutable-release-tags ruleset: POST" "names the ruleset request"
  assert_contains "$protection_output" "Dry run finished: nothing was changed" "says so"
}

test_the_repository_is_taken_from_the_clone_when_not_given() {
  create_sandbox
  run_protection
  assert_equals 0 "$protection_exit_code" "succeeds: ${protection_output}"
  assert_contains "$(gh_calls)" "repo view" "asks gh"
  assert_contains "$(gh_calls)" "repos/owner/repo/branches/develop/protection" "uses its answer"
}

test_a_repository_that_cannot_be_determined_is_reported() {
  create_sandbox
  export FAKE_REPO_VIEW_FAILS=1
  run_protection
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "pass --repository OWNER/NAME" "says what to do"
  assert_not_contains "$(gh_calls)" "--method" "nothing is sent"
}

test_an_invalid_repository_is_rejected_before_any_request() {
  create_sandbox
  for invalid in "owner" "owner/re po" "owner/repo/extra" "owner/repo;id"; do
    run_protection --repository "$invalid"
    assert_equals 1 "$protection_exit_code" "fails for '${invalid}'"
    assert_contains "$protection_output" "Invalid repository" "says why for '${invalid}'"
  done
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_an_unknown_option_is_rejected() {
  create_sandbox
  run_protection_on_the_repository --force
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "Unknown option: --force" "names it"
  assert_contains "$protection_output" "Usage:" "shows the usage"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_a_repository_option_without_a_value_is_rejected() {
  create_sandbox
  run_protection --repository
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "--repository needs a value" "says why"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_help_prints_the_usage_and_contacts_nobody() {
  create_sandbox
  run_protection --help
  assert_equals 0 "$protection_exit_code" "succeeds"
  assert_contains "$protection_output" "Usage: protect-branches.sh" "shows the usage"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_a_missing_gh_cli_is_reported() {
  create_sandbox
  protection_exit_code=0
  protection_output="$(PATH="$(create_path_without gh)" bash "${TREE}/scripts/protect-branches.sh" --repository "$REPOSITORY_UNDER_TEST" 2>&1)" || protection_exit_code=$?
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "The gh CLI is not installed" "says why"
}

test_a_missing_list_of_required_checks_is_reported() {
  create_sandbox
  rm "${TREE}/${REQUIRED_CHECKS_PATH}"
  run_protection_on_the_repository
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "Cannot read the list of required checks" "says why"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_an_empty_list_of_required_checks_is_refused() {
  create_sandbox
  : >"${TREE}/${REQUIRED_CHECKS_PATH}"
  run_protection_on_the_repository
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "list of required checks is empty" "says why"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_an_invalid_check_name_is_refused() {
  create_sandbox
  printf 'pre-commit\nshell tests\n' >"${TREE}/${REQUIRED_CHECKS_PATH}"
  run_protection_on_the_repository
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "Invalid check name 'shell tests'" "names the check"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_a_refused_request_is_reported_and_stops_the_run() {
  create_sandbox
  export FAKE_FAIL_ON="branches/qa"
  run_protection_on_the_repository
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "GitHub refused to protect qa in owner/repo" "names what failed"
  assert_contains "$(gh_calls)" "branches/develop/protection" "develop came first"
  assert_not_contains "$(gh_calls)" "branches/main/protection" "main is not attempted after a failure"
  assert_not_contains "$(gh_calls)" "rulesets" "nor the tag ruleset"
  assert_not_contains "$protection_output" "Protected develop" "no success message"
}

test_a_failure_to_list_the_rulesets_is_reported() {
  create_sandbox
  export FAKE_LIST_FAILS=1
  run_protection_on_the_repository
  assert_equals 1 "$protection_exit_code" "fails"
  assert_contains "$protection_output" "Could not list the rulesets of owner/repo" "says why"
  assert_not_contains "$(gh_calls)" "--method POST" "no ruleset is created blindly"
}

test_every_required_check_is_a_job_of_a_workflow() {
  local check workflow found
  while IFS= read -r check; do
    found=false
    for workflow in "${WORKFLOWS_DIRECTORY}"/*.yml; do
      if grep -qx "$check" < <(job_ids_of "$workflow"); then
        found=true
      fi
    done
    if [[ "$found" != true ]]; then
      fail_test "the required check '${check}' is not a job id in ${WORKFLOWS_DIRECTORY}: no job would report it and every merge would be blocked"
    fi
  done <"${REPO_ROOT}/${REQUIRED_CHECKS_PATH}"
}

test_every_job_of_a_pull_request_workflow_is_a_required_check() {
  local workflow job
  for workflow in "${WORKFLOWS_DIRECTORY}"/*.yml; do
    runs_on_pull_requests "$workflow" || continue
    while IFS= read -r job; do
      if ! grep -qx "$job" "${REPO_ROOT}/${REQUIRED_CHECKS_PATH}"; then
        fail_test "the job '${job}' of $(basename "$workflow") runs on pull requests but is not in ${REQUIRED_CHECKS_PATH}"
      fi
    done < <(job_ids_of "$workflow")
  done
}

test_the_job_reader_finds_the_jobs_of_a_workflow() {
  create_sandbox
  cat >"${SANDBOX}/sample.yml" <<'WORKFLOW'
name: Sample
on:
  pull_request:
jobs:
  first-job:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
  second_job:
    runs-on: ubuntu-latest
# a comment
permissions: {}
WORKFLOW
  assert_equals "first-job second_job" "$(job_ids_of "${SANDBOX}/sample.yml" | tr '\n' ' ' | sed 's/ $//')" "both jobs, nothing else"
  runs_on_pull_requests "${SANDBOX}/sample.yml" || fail_test "a pull_request trigger is not detected"
}

run_test test_every_protected_branch_gets_a_protection_rule
run_test test_the_protection_requires_the_listed_checks_and_binds_administrators
run_test test_the_required_checks_come_from_the_list_file
run_test test_the_tag_ruleset_is_created_when_it_does_not_exist
run_test test_an_existing_tag_ruleset_is_updated_in_place
run_test test_a_dry_run_shows_the_documents_and_changes_nothing
run_test test_the_repository_is_taken_from_the_clone_when_not_given
run_test test_a_repository_that_cannot_be_determined_is_reported
run_test test_an_invalid_repository_is_rejected_before_any_request
run_test test_an_unknown_option_is_rejected
run_test test_a_repository_option_without_a_value_is_rejected
run_test test_help_prints_the_usage_and_contacts_nobody
run_test test_a_missing_gh_cli_is_reported
run_test test_a_missing_list_of_required_checks_is_reported
run_test test_an_empty_list_of_required_checks_is_refused
run_test test_an_invalid_check_name_is_refused
run_test test_a_refused_request_is_reported_and_stops_the_run
run_test test_a_failure_to_list_the_rulesets_is_reported
run_test test_every_required_check_is_a_job_of_a_workflow
run_test test_every_job_of_a_pull_request_workflow_is_a_required_check
run_test test_the_job_reader_finds_the_jobs_of_a_workflow
finish_tests
