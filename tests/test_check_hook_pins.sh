#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for scripts/check-hook-pins.sh. git is stubbed: it answers `git ls-remote` from a file of
# "<sha><TAB><ref>" lines, so the tests never touch the network.
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

readonly CHECK_SCRIPT="${REPO_ROOT}/scripts/check-hook-pins.sh"
readonly SHA_LENGTH=40

repeat_character() { printf "%${2}s" '' | tr ' ' "$1"; }

create_sandbox() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  mkdir -p "${SANDBOX}/stubs"
  COMMIT_A="$(repeat_character a "$SHA_LENGTH")"
  COMMIT_B="$(repeat_character b "$SHA_LENGTH")"
  COMMIT_C="$(repeat_character c "$SHA_LENGTH")"
  REFS_FILE="${SANDBOX}/refs"
  CONFIG_FILE="${SANDBOX}/pre-commit-config.yaml"
  export FAKE_REFS_FILE="$REFS_FILE"
  : >"$REFS_FILE"
  write_stub git <<'STUB'
[ -z "${FAKE_GIT_FAILS:-}" ] || exit 1
shift 2
for pattern in "$@"; do
  awk -F'\t' -v pattern="$pattern" '$2 == pattern' "$FAKE_REFS_FILE"
done
STUB
}

add_ref() { printf '%s\t%s\n' "$1" "$2" >>"$REFS_FILE"; }

write_config() { cat >"$CONFIG_FILE"; }

run_check() {
  check_exit_code=0
  check_output="$(PATH="${SANDBOX}/stubs:${PATH}" bash "$CHECK_SCRIPT" "$CONFIG_FILE" 2>&1)" || check_exit_code=$?
}

test_correct_pins_are_accepted() {
  create_sandbox
  add_ref "$COMMIT_A" refs/tags/v1.0.0
  add_ref "$COMMIT_B" refs/tags/2.1.0
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}  # frozen: v1.0.0
    hooks:
      - id: one
  - repo: https://example.test/second
    rev: ${COMMIT_B}   # frozen: 2.1.0
    hooks:
      - id: two
CONFIG
  run_check
  assert_equals 0 "$check_exit_code" "all pins are fine: ${check_output}"
  assert_contains "$check_output" "2 hook pin(s) verified" "counts the pins"
}

test_an_annotated_tag_is_compared_by_the_commit_it_points_at() {
  create_sandbox
  add_ref "$COMMIT_B" refs/tags/v1.0.0
  add_ref "$COMMIT_A" 'refs/tags/v1.0.0^{}'
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}  # frozen: v1.0.0
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 0 "$check_exit_code" "the commit behind the tag object counts: ${check_output}"
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_B}  # frozen: v1.0.0
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "pinning the tag object itself is wrong"
}

test_a_tag_instead_of_a_sha_is_refused() {
  create_sandbox
  write_config <<'CONFIG'
repos:
  - repo: https://example.test/first
    rev: v1.0.0
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "is not a full commit SHA" "says why"
}

test_a_short_sha_is_refused() {
  create_sandbox
  write_config <<'CONFIG'
repos:
  - repo: https://example.test/first
    rev: aaaaaaa  # frozen: v1.0.0
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "is not a full commit SHA" "says why"
}

test_a_pin_without_the_frozen_comment_is_refused() {
  create_sandbox
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "no '# frozen: <tag>' comment" "says why"
}

test_a_tag_moved_upstream_is_detected_with_both_commits() {
  create_sandbox
  add_ref "$COMMIT_B" refs/tags/v1.0.0
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}  # frozen: v1.0.0
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "points at ${COMMIT_B}, but the pin is ${COMMIT_A}" "shows the upstream and the pinned commit"
}

test_a_comment_naming_the_wrong_tag_is_detected() {
  create_sandbox
  add_ref "$COMMIT_A" refs/tags/v1.0.0
  add_ref "$COMMIT_C" refs/tags/v2.0.0
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}  # frozen: v2.0.0
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "the comment lies about the version"
  assert_contains "$check_output" "tag v2.0.0 points at ${COMMIT_C}" "names the tag the comment claims"
}

test_a_tag_that_does_not_exist_is_reported() {
  create_sandbox
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}  # frozen: v9.9.9
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "tag v9.9.9 was not found" "says why"
}

test_an_unreachable_repository_is_not_treated_as_a_pass() {
  create_sandbox
  export FAKE_GIT_FAILS=1
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}  # frozen: v1.0.0
    hooks:
      - id: one
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "a network failure must fail the check"
  assert_contains "$check_output" "unreachable" "says why"
}

test_every_problem_is_reported_not_just_the_first() {
  create_sandbox
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: v1.0.0
    hooks:
      - id: one
  - repo: https://example.test/second
    rev: ${COMMIT_A}
    hooks:
      - id: two
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "2 hook pin problem(s)" "counts both"
}

test_local_hooks_are_ignored() {
  create_sandbox
  add_ref "$COMMIT_A" refs/tags/v1.0.0
  write_config <<CONFIG
repos:
  - repo: https://example.test/first
    rev: ${COMMIT_A}  # frozen: v1.0.0
    hooks:
      - id: one
  - repo: local
    hooks:
      - id: own
        entry: scripts/own.sh
        language: script
CONFIG
  run_check
  assert_equals 0 "$check_exit_code" "a local hook has nothing to pin: ${check_output}"
  assert_contains "$check_output" "1 hook pin(s) verified" "only the external hook is counted"
}

test_a_configuration_without_external_hooks_is_refused() {
  create_sandbox
  write_config <<'CONFIG'
repos:
  - repo: local
    hooks:
      - id: own
CONFIG
  run_check
  assert_equals 1 "$check_exit_code" "an empty result is suspicious, not a pass"
  assert_contains "$check_output" "No hook repositories found" "says why"
}

test_a_missing_configuration_is_reported() {
  create_sandbox
  run_check
  assert_equals 1 "$check_exit_code" "fails"
  assert_contains "$check_output" "Cannot read the hook configuration" "says why"
}

run_test test_correct_pins_are_accepted
run_test test_an_annotated_tag_is_compared_by_the_commit_it_points_at
run_test test_a_tag_instead_of_a_sha_is_refused
run_test test_a_short_sha_is_refused
run_test test_a_pin_without_the_frozen_comment_is_refused
run_test test_a_tag_moved_upstream_is_detected_with_both_commits
run_test test_a_comment_naming_the_wrong_tag_is_detected
run_test test_a_tag_that_does_not_exist_is_reported
run_test test_an_unreachable_repository_is_not_treated_as_a_pass
run_test test_every_problem_is_reported_not_just_the_first
run_test test_local_hooks_are_ignored
run_test test_a_configuration_without_external_hooks_is_refused
run_test test_a_missing_configuration_is_reported
finish_tests
