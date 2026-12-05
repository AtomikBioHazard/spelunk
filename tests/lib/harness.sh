# shellcheck shell=bash
# SPDX-License-Identifier: MIT
# Minimal test harness for spelunk shell tests. Source this file; do not execute it.
# Each test runs in its own subshell; the first failed assertion ends that test.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export REPO_ROOT
readonly REPO_ROOT

tests_run=0
tests_failed=0

fail_test() {
  printf '    assertion failed: %s\n' "$1" >&2
  exit 1
}

assert_equals() {
  local expected="$1" actual="$2" description="$3"
  if [[ "$expected" != "$actual" ]]; then
    fail_test "${description} (expected '${expected}', got '${actual}')"
  fi
}

assert_contains() {
  local haystack="$1" needle="$2" description="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    fail_test "${description} (missing '${needle}' in: ${haystack})"
  fi
}

assert_not_contains() {
  local haystack="$1" needle="$2" description="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    fail_test "${description} (unexpected '${needle}' in: ${haystack})"
  fi
}

assert_file_exists() {
  local path="$1" description="$2"
  if [[ ! -e "$path" ]]; then
    fail_test "${description} (missing ${path})"
  fi
}

assert_file_missing() {
  local path="$1" description="$2"
  if [[ -e "$path" ]]; then
    fail_test "${description} (unexpected ${path})"
  fi
}

assert_file_mode() {
  local path="$1" expected_mode="$2" description="$3"
  assert_equals "$expected_mode" "$(stat -c '%a' "$path")" "$description"
}

assert_files_identical() {
  local expected_path="$1" actual_path="$2" description="$3"
  if ! cmp -s "$expected_path" "$actual_path"; then
    fail_test "${description} (${actual_path} differs from ${expected_path})"
  fi
}

# Writes an executable stub named $1 into ${SANDBOX}/stubs; its body is read from stdin.
write_stub() {
  local stub_path="${SANDBOX}/stubs/$1"
  {
    printf '#!/bin/sh\n'
    cat
  } >"$stub_path"
  chmod +x "$stub_path"
}

# Creates a directory of links to everything in /usr/bin except the given command, and prints its
# path. Used to simulate a machine where that command is not installed.
create_path_without() {
  local excluded_command="$1" directory="${SANDBOX}/path-without-$1"
  mkdir -p "$directory"
  ln -s /usr/bin/* "${directory}/"
  rm -f "${directory}/${excluded_command}"
  printf '%s' "$directory"
}

# Creates ${SANDBOX}/repo as an empty git repository on main, with copies of scripts/ and lib/, so a
# script can be tested against history it controls. FIXTURE holds the repository path.
init_fixture_repository() {
  FIXTURE="${SANDBOX}/repo"
  mkdir -p "$FIXTURE"
  git -C "$FIXTURE" init -q -b main
  git -C "$FIXTURE" config user.name "Test Author"
  git -C "$FIXTURE" config user.email "test@example.com"
  git -C "$FIXTURE" config commit.gpgsign false
  cp -r "${REPO_ROOT}/scripts" "${REPO_ROOT}/lib" "${FIXTURE}/"
}

# Commits everything in the fixture repository with the message given as $1.
commit_fixture() {
  git -C "$FIXTURE" add -A
  git -C "$FIXTURE" commit -q -m "$1"
}

run_test() {
  local test_name="$1"
  tests_run=$((tests_run + 1))
  if ("$test_name"); then
    printf 'ok    %s\n' "$test_name"
    return 0
  fi
  printf 'FAIL  %s\n' "$test_name"
  tests_failed=$((tests_failed + 1))
}

finish_tests() {
  printf '\n%d tests, %d failed\n' "$tests_run" "$tests_failed"
  [[ "$tests_failed" -eq 0 ]]
}
