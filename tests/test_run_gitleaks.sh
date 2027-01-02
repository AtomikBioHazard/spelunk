#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for scripts/run-gitleaks.sh. docker is stubbed: it records its arguments and exits with the
# status the test chooses, so nothing is pulled or scanned.
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

readonly DIGEST_LENGTH=64
readonly IMAGE_NAME="ghcr.io/example/gitleaks"

repeat_character() { printf "%${2}s" '' | tr ' ' "$1"; }

create_sandbox() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  mkdir -p "${SANDBOX}/stubs"
  init_fixture_repository
  mkdir -p "${FIXTURE}/tools/gitleaks"
  DIGEST="sha256:$(repeat_character a "$DIGEST_LENGTH")"
  PINNED_IMAGE="${IMAGE_NAME}:v1.2.3@${DIGEST}"
  DOCKER_CALLS="${SANDBOX}/docker-calls"
  write_stub docker <<STUB
printf '%s\n' "\$@" >"${DOCKER_CALLS}"
exit "\${FAKE_DOCKER_EXIT:-0}"
STUB
}

write_manifest() { cat >"${FIXTURE}/tools/gitleaks/Dockerfile"; }

run_scan() {
  scan_exit_code=0
  scan_output="$(PATH="${SANDBOX}/stubs:${TEST_BASE_PATH:-$PATH}" bash "${FIXTURE}/scripts/run-gitleaks.sh" "$@" 2>&1)" || scan_exit_code=$?
}

docker_was_called() { [[ -e "$DOCKER_CALLS" ]]; }

test_dependabot_watches_the_directory_that_holds_the_manifest() {
  local manifest_directory dependabot_directory
  manifest_directory="$(grep -oE 'REPOSITORY_ROOT\}/[^"]+/Dockerfile' "${REPO_ROOT}/scripts/run-gitleaks.sh" | sed -e 's|REPOSITORY_ROOT}/||' -e 's|/Dockerfile$||')"
  dependabot_directory="$(awk '/package-ecosystem: docker/ { found = 1; next } found && /directory:/ { print $2; exit }' "${REPO_ROOT}/.github/dependabot.yml")"
  assert_file_exists "${REPO_ROOT}/${manifest_directory}/Dockerfile" "the script reads a manifest that exists"
  assert_equals "/${manifest_directory}" "$dependabot_directory" "Dependabot must watch the directory of the manifest, or updates silently stop"
  case "/${manifest_directory}/" in
    */.*) fail_test "the manifest is under a hidden directory (${manifest_directory}); Dependabot's docker ecosystem does not update those" ;;
  esac
}

test_the_pinned_image_is_run_with_the_expected_arguments() {
  create_sandbox
  write_manifest <<MANIFEST
# FROM something/else:latest is a comment and must be ignored
FROM ${PINNED_IMAGE}
MANIFEST
  run_scan
  assert_equals 0 "$scan_exit_code" "scan succeeds: ${scan_output}"
  local expected
  expected="$(printf '%s\n' run --rm --volume "${FIXTURE}:/repo:ro" "$PINNED_IMAGE" git --redact --no-banner "--log-opts=--all" /repo)"
  assert_equals "$expected" "$(cat "$DOCKER_CALLS")" "the full history is scanned, read-only, with the pinned image"
}

test_another_directory_can_be_scanned() {
  create_sandbox
  write_manifest <<<"FROM ${PINNED_IMAGE}"
  mkdir -p "${SANDBOX}/other/.git"
  run_scan "${SANDBOX}/other"
  assert_equals 0 "$scan_exit_code" "scan succeeds: ${scan_output}"
  assert_contains "$(cat "$DOCKER_CALLS")" "${SANDBOX}/other:/repo:ro" "the given directory is mounted"
}

test_a_leak_makes_the_script_fail() {
  create_sandbox
  write_manifest <<<"FROM ${PINNED_IMAGE}"
  export FAKE_DOCKER_EXIT=1
  run_scan
  assert_equals 1 "$scan_exit_code" "the scanner's failure status is not swallowed"
}

test_an_image_pinned_only_by_tag_is_refused() {
  create_sandbox
  write_manifest <<<"FROM ${IMAGE_NAME}:v1.2.3"
  run_scan
  assert_equals 1 "$scan_exit_code" "fails"
  assert_contains "$scan_output" "must be pinned by tag and digest" "says why"
  if docker_was_called; then fail_test "docker ran with an unpinned image"; fi
}

test_an_image_pinned_only_by_digest_is_refused() {
  create_sandbox
  write_manifest <<<"FROM ${IMAGE_NAME}@${DIGEST}"
  run_scan
  assert_equals 1 "$scan_exit_code" "Dependabot needs the tag to propose updates"
  assert_contains "$scan_output" "must be pinned by tag and digest" "says why"
}

test_a_truncated_digest_is_refused() {
  create_sandbox
  write_manifest <<<"FROM ${IMAGE_NAME}:v1.2.3@sha256:abc123"
  run_scan
  assert_equals 1 "$scan_exit_code" "fails"
  assert_contains "$scan_output" "must be pinned by tag and digest" "says why"
}

test_a_manifest_without_a_from_line_is_refused() {
  create_sandbox
  write_manifest <<<"# nothing to run"
  run_scan
  assert_equals 1 "$scan_exit_code" "fails"
  assert_contains "$scan_output" "exactly one FROM line" "says why"
}

test_a_manifest_with_two_from_lines_is_refused() {
  create_sandbox
  write_manifest <<MANIFEST
FROM ${PINNED_IMAGE}
FROM ${PINNED_IMAGE}
MANIFEST
  run_scan
  assert_equals 1 "$scan_exit_code" "it would be unclear which image runs"
  assert_contains "$scan_output" "exactly one FROM line" "says why"
}

test_a_missing_manifest_is_reported() {
  create_sandbox
  run_scan
  assert_equals 1 "$scan_exit_code" "fails"
  assert_contains "$scan_output" "Cannot read the gitleaks image manifest" "says why"
}

test_a_missing_docker_is_reported() {
  create_sandbox
  write_manifest <<<"FROM ${PINNED_IMAGE}"
  rm "${SANDBOX}/stubs/docker"
  TEST_BASE_PATH="$(create_path_without docker)"
  export TEST_BASE_PATH
  run_scan
  assert_equals 1 "$scan_exit_code" "fails"
  assert_contains "$scan_output" "Docker is required" "says why"
}

test_a_directory_that_is_not_a_repository_is_refused() {
  create_sandbox
  write_manifest <<<"FROM ${PINNED_IMAGE}"
  mkdir -p "${SANDBOX}/plain"
  run_scan "${SANDBOX}/plain"
  assert_equals 1 "$scan_exit_code" "fails"
  assert_contains "$scan_output" "is not a git repository" "says why"
  if docker_was_called; then fail_test "docker ran on something that is not a repository"; fi
}

run_test test_dependabot_watches_the_directory_that_holds_the_manifest
run_test test_the_pinned_image_is_run_with_the_expected_arguments
run_test test_another_directory_can_be_scanned
run_test test_a_leak_makes_the_script_fail
run_test test_an_image_pinned_only_by_tag_is_refused
run_test test_an_image_pinned_only_by_digest_is_refused
run_test test_a_truncated_digest_is_refused
run_test test_a_manifest_without_a_from_line_is_refused
run_test test_a_manifest_with_two_from_lines_is_refused
run_test test_a_missing_manifest_is_reported
run_test test_a_missing_docker_is_reported
run_test test_a_directory_that_is_not_a_repository_is_refused
finish_tests
