#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for scripts/open-promotion-pr.sh. The gh CLI is stubbed: the stub records every call and
# answers from environment variables, so nothing touches GitHub.
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

readonly PROMOTION_SCRIPT="${REPO_ROOT}/scripts/open-promotion-pr.sh"

create_sandbox() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  mkdir -p "${SANDBOX}/stubs"
  export GH_TOKEN="test-token"
  export GH_REPO="owner/repo"
  GH_CALLS="${SANDBOX}/gh-calls"
  write_stub gh <<STUB
echo "\$*" >> "${GH_CALLS}"
case "\$1 \$2" in
  "pr list") printf '%s' "\${FAKE_OPEN_PULL_REQUEST:-}" ;;
  "api repos/owner/repo/compare/main...qa") printf '%s' "\${FAKE_AHEAD_BY:-1}" ;;
  "pr create")
    [ -z "\${FAKE_CREATE_FAILS:-}" ] || exit 1
    echo "https://example.test/pull/1"
    ;;
esac
STUB
}

run_promotion() {
  promotion_exit_code=0
  promotion_output="$(PATH="${SANDBOX}/stubs:${PATH}" bash "$PROMOTION_SCRIPT" 2>&1)" || promotion_exit_code=$?
}

gh_calls() { cat "$GH_CALLS" 2>/dev/null || true; }

test_a_pull_request_is_opened_when_qa_is_ahead_and_none_is_open() {
  create_sandbox
  run_promotion
  assert_equals 0 "$promotion_exit_code" "succeeds: ${promotion_output}"
  assert_contains "$(gh_calls)" "pr create --base main --head qa --title release: promote qa to main" "creates qa to main"
  assert_contains "$promotion_output" "Opened the promotion pull request" "says so"
}

test_an_open_promotion_pull_request_is_not_duplicated() {
  create_sandbox
  export FAKE_OPEN_PULL_REQUEST=12
  run_promotion
  assert_equals 0 "$promotion_exit_code" "succeeds"
  assert_contains "$promotion_output" "#12 is already open" "names the open pull request"
  assert_not_contains "$(gh_calls)" "pr create" "no second pull request"
  assert_not_contains "$(gh_calls)" "compare" "no pointless comparison"
}

test_nothing_is_opened_when_qa_has_no_new_commits() {
  create_sandbox
  export FAKE_AHEAD_BY=0
  run_promotion
  assert_equals 0 "$promotion_exit_code" "succeeds"
  assert_contains "$promotion_output" "Nothing to promote" "says so"
  assert_not_contains "$(gh_calls)" "pr create" "no pull request"
}

test_a_missing_token_is_reported_with_the_secret_name() {
  create_sandbox
  export GH_TOKEN=""
  run_promotion
  assert_equals 1 "$promotion_exit_code" "fails"
  assert_contains "$promotion_output" "PROMOTION_TOKEN" "names the secret to add"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_a_missing_repository_is_reported() {
  create_sandbox
  export GH_REPO=""
  run_promotion
  assert_equals 1 "$promotion_exit_code" "fails"
  assert_contains "$promotion_output" "GH_REPO is empty" "says why"
  assert_equals "" "$(gh_calls)" "GitHub is not contacted"
}

test_a_failure_to_create_the_pull_request_is_not_hidden() {
  create_sandbox
  export FAKE_CREATE_FAILS=1
  run_promotion
  if ((promotion_exit_code == 0)); then
    fail_test "the script reported success although gh pr create failed"
  fi
  assert_not_contains "$promotion_output" "Opened the promotion pull request" "no false success message"
}

run_test test_a_pull_request_is_opened_when_qa_is_ahead_and_none_is_open
run_test test_an_open_promotion_pull_request_is_not_duplicated
run_test test_nothing_is_opened_when_qa_has_no_new_commits
run_test test_a_missing_token_is_reported_with_the_secret_name
run_test test_a_missing_repository_is_reported
run_test test_a_failure_to_create_the_pull_request_is_not_hidden
finish_tests
