#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for scripts/verify-release.sh. Each test builds a small git history of its own and checks
# whether a tag may be released from it.
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

readonly MAIN_REF="refs/remotes/origin/main"
readonly RELEASE_VERSION="1.2.0"
readonly RELEASE_CHANGELOG='# Changelog

## [1.2.0] - 2026-01-01

### Added

- Something.'

create_release_fixture() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  init_fixture_repository
  printf '%s\n' "$RELEASE_VERSION" >"${FIXTURE}/VERSION"
  printf '%s\n' "$RELEASE_CHANGELOG" >"${FIXTURE}/CHANGELOG.md"
  commit_fixture "feat: release content"
  git -C "$FIXTURE" update-ref "$MAIN_REF" HEAD
}

run_verify() {
  verify_exit_code=0
  verify_output="$(bash "${FIXTURE}/scripts/verify-release.sh" "$@" 2>&1)" || verify_exit_code=$?
}

test_a_correct_release_from_main_is_allowed() {
  create_release_fixture
  git -C "$FIXTURE" tag "v${RELEASE_VERSION}"
  run_verify "v${RELEASE_VERSION}"
  assert_equals 0 "$verify_exit_code" "release is allowed: ${verify_output}"
  assert_contains "$verify_output" "is allowed" "says so"
}

test_a_tag_on_an_older_commit_of_main_is_still_on_main() {
  create_release_fixture
  git -C "$FIXTURE" tag "v${RELEASE_VERSION}"
  printf 'later\n' >"${FIXTURE}/later.txt"
  commit_fixture "feat: later work"
  git -C "$FIXTURE" update-ref "$MAIN_REF" HEAD
  run_verify "v${RELEASE_VERSION}"
  assert_equals 0 "$verify_exit_code" "an ancestor of main counts as being on main"
}

test_a_tag_that_does_not_match_the_version_file_is_refused() {
  create_release_fixture
  git -C "$FIXTURE" tag "v1.2.1"
  run_verify "v1.2.1"
  assert_equals 1 "$verify_exit_code" "fails"
  assert_contains "$verify_output" "does not match the VERSION file" "says why"
}

test_a_release_without_a_dated_changelog_section_is_refused() {
  create_release_fixture
  printf '# Changelog\n\n## [Unreleased]\n\n- Not released yet.\n' >"${FIXTURE}/CHANGELOG.md"
  commit_fixture "docs: undate the changelog"
  git -C "$FIXTURE" update-ref "$MAIN_REF" HEAD
  git -C "$FIXTURE" tag "v${RELEASE_VERSION}"
  run_verify "v${RELEASE_VERSION}"
  assert_equals 1 "$verify_exit_code" "fails"
  assert_contains "$verify_output" "no dated section" "says why"
}

test_a_tag_that_is_not_on_main_is_refused() {
  create_release_fixture
  git -C "$FIXTURE" switch -q -c topic
  printf 'topic\n' >"${FIXTURE}/topic.txt"
  commit_fixture "feat: work that never reached main"
  git -C "$FIXTURE" tag "v${RELEASE_VERSION}"
  run_verify "v${RELEASE_VERSION}"
  assert_equals 1 "$verify_exit_code" "fails"
  assert_contains "$verify_output" "not on main" "says why"
}

test_a_tag_that_does_not_exist_is_refused() {
  create_release_fixture
  run_verify "v${RELEASE_VERSION}"
  assert_equals 1 "$verify_exit_code" "fails"
  assert_contains "$verify_output" "does not exist" "says why"
}

test_a_missing_main_reference_is_reported_as_such() {
  create_release_fixture
  git -C "$FIXTURE" tag "v${RELEASE_VERSION}"
  git -C "$FIXTURE" update-ref -d "$MAIN_REF"
  run_verify "v${RELEASE_VERSION}"
  assert_equals 1 "$verify_exit_code" "fails"
  assert_contains "$verify_output" "is not available" "does not blame the tag"
}

test_names_that_are_not_release_tags_are_refused() {
  create_release_fixture
  local name
  for name in "" "1.2.0" "v1.2" "v1.2.0-rc1" "V1.2.0" "v1.2.0.1"; do
    run_verify "$name"
    assert_equals 1 "$verify_exit_code" "'${name}' is refused"
    assert_contains "$verify_output" "is not a release tag" "'${name}' is explained"
  done
}

run_test test_a_correct_release_from_main_is_allowed
run_test test_a_tag_on_an_older_commit_of_main_is_still_on_main
run_test test_a_tag_that_does_not_match_the_version_file_is_refused
run_test test_a_release_without_a_dated_changelog_section_is_refused
run_test test_a_tag_that_is_not_on_main_is_refused
run_test test_a_tag_that_does_not_exist_is_refused
run_test test_a_missing_main_reference_is_reported_as_such
run_test test_names_that_are_not_release_tags_are_refused
finish_tests
