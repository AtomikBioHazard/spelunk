#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for scripts/check-commit-messages.sh. The pre-commit command is stubbed (it rejects any message
# containing the word BAD) and each test builds a git history of its own.
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

create_sandbox() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  mkdir -p "${SANDBOX}/stubs"
  init_fixture_repository
  CHECKED_MESSAGES="${SANDBOX}/checked-messages"
  write_stub pre-commit <<STUB
message="\$(cat "\$5")"
printf '%s\n--\n' "\$message" >> "${CHECKED_MESSAGES}"
case "\$message" in
  *BAD*) exit 1 ;;
esac
STUB
  printf 'start\n' >"${FIXTURE}/file.txt"
  commit_fixture "chore: starting point"
  BASE_COMMIT="$(git -C "$FIXTURE" rev-parse HEAD)"
}

add_commit() {
  printf '%s\n' "$1" >>"${FIXTURE}/file.txt"
  commit_fixture "$1"
}

run_check() {
  check_exit_code=0
  check_output="$(PATH="${SANDBOX}/stubs:${PATH}" bash "${FIXTURE}/scripts/check-commit-messages.sh" "$@" 2>&1)" || check_exit_code=$?
}

checked_messages() { cat "$CHECKED_MESSAGES" 2>/dev/null || true; }

test_good_messages_pass() {
  create_sandbox
  add_commit "feat: first change"
  add_commit "fix: second change"
  run_check "$BASE_COMMIT" HEAD
  assert_equals 0 "$check_exit_code" "all good: ${check_output}"
  assert_contains "$check_output" "2 commit message(s) checked" "counts the commits"
}

test_every_bad_message_is_reported_not_just_the_first() {
  create_sandbox
  add_commit "BAD first"
  add_commit "feat: fine"
  add_commit "BAD third"
  run_check "$BASE_COMMIT" HEAD
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "2 of 3 commit message(s) break the rules" "counts the bad ones"
  assert_contains "$(checked_messages)" "feat: fine" "checking continued after the first failure"
}

test_merge_commits_are_not_checked() {
  create_sandbox
  git -C "$FIXTURE" switch -q -c topic
  printf 'topic\n' >"${FIXTURE}/topic.txt"
  commit_fixture "feat: on the topic branch"
  git -C "$FIXTURE" switch -q main
  add_commit "fix: on main"
  git -C "$FIXTURE" merge -q --no-ff topic -m "Merge branch topic into main"
  assert_equals 2 "$(git -C "$FIXTURE" log -1 --format=%P | wc -w)" "the fixture really contains a merge commit"
  run_check "$BASE_COMMIT" HEAD
  assert_equals 0 "$check_exit_code" "a merge message is not judged: ${check_output}"
  assert_not_contains "$(checked_messages)" "Merge branch" "the merge commit was skipped"
  assert_contains "$check_output" "2 commit message(s) checked" "only the two real commits"
}

test_the_whole_message_reaches_the_hooks_including_the_body() {
  create_sandbox
  printf 'change\n' >>"${FIXTURE}/file.txt"
  git -C "$FIXTURE" add -A
  git -C "$FIXTURE" commit -q -m "feat: with a body" -m "the body text"
  run_check "$BASE_COMMIT" HEAD
  assert_contains "$(checked_messages)" "the body text" "a body-checking hook can see the body"
}

commit_as_dependabot() {
  printf '%s\n' "$1" >>"${FIXTURE}/file.txt"
  git -C "$FIXTURE" add -A
  GIT_AUTHOR_NAME="dependabot[bot]" git -C "$FIXTURE" commit -q -m "$1" -m "Signed-off-by: dependabot[bot]"
}

test_a_dependabot_commit_is_judged_on_its_subject_only() {
  create_sandbox
  commit_as_dependabot "chore: bump a hook"
  run_check "$BASE_COMMIT" HEAD
  assert_equals 0 "$check_exit_code" "the trailers are tolerated: ${check_output}"
  assert_contains "$(checked_messages)" "chore: bump a hook" "the subject reached the hooks"
  assert_not_contains "$(checked_messages)" "Signed-off-by" "the trailers did not"
}

test_a_dependabot_commit_with_a_bad_subject_is_still_reported() {
  create_sandbox
  commit_as_dependabot "BAD subject"
  run_check "$BASE_COMMIT" HEAD
  assert_equals 1 "$check_exit_code" "the subject is still checked"
}

test_a_body_from_anyone_else_is_still_checked() {
  create_sandbox
  printf 'change\n' >>"${FIXTURE}/file.txt"
  git -C "$FIXTURE" add -A
  git -C "$FIXTURE" commit -q -m "feat: with a body" -m "BAD body"
  run_check "$BASE_COMMIT" HEAD
  assert_equals 1 "$check_exit_code" "a human commit keeps the single-line rule"
}

test_only_the_author_counts_not_the_committer() {
  create_sandbox
  printf 'change\n' >>"${FIXTURE}/file.txt"
  git -C "$FIXTURE" add -A
  GIT_COMMITTER_NAME="dependabot[bot]" git -C "$FIXTURE" commit -q -m "feat: with a body" -m "BAD body"
  run_check "$BASE_COMMIT" HEAD
  assert_equals 1 "$check_exit_code" "a human author keeps the single-line rule whoever commits"
}

test_an_empty_range_is_fine() {
  create_sandbox
  run_check "$BASE_COMMIT" HEAD
  assert_equals 0 "$check_exit_code" "nothing to check is not an error"
  assert_contains "$check_output" "0 commit message(s) checked" "says so"
}

test_missing_arguments_are_reported() {
  create_sandbox
  run_check "$BASE_COMMIT"
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "Usage: check-commit-messages.sh BASE HEAD" "prints the usage"
}

run_test test_good_messages_pass
run_test test_every_bad_message_is_reported_not_just_the_first
run_test test_merge_commits_are_not_checked
run_test test_the_whole_message_reaches_the_hooks_including_the_body
run_test test_a_dependabot_commit_is_judged_on_its_subject_only
run_test test_a_dependabot_commit_with_a_bad_subject_is_still_reported
run_test test_a_body_from_anyone_else_is_still_checked
run_test test_only_the_author_counts_not_the_committer
run_test test_an_empty_range_is_fine
run_test test_missing_arguments_are_reported
finish_tests
