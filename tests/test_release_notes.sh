#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for scripts/release-notes.sh: it must extract the right dated section for a version, and
# refuse anything that could produce wrong or empty release notes.
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

readonly NOTES_SCRIPT="${REPO_ROOT}/scripts/release-notes.sh"
readonly SAMPLE_CHANGELOG='# Changelog

## [Unreleased]

### Added

- Pending entry.

## [1.2.0] - 2026-01-01

### Added

- First entry.

- Entry after a blank line.

### Fixed

- A fix.


## [1.1.0] - 2025-12-01

### Added

- Older entry.

## [1.0.0]

### Added

- Undated section.

## [0.9.0] - 2025-11-01

## [0.8.0] - 2025-10-01

### Added

- Last section in the file.'

create_sample() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  CHANGELOG="${SANDBOX}/CHANGELOG.md"
  printf '%s\n' "$SAMPLE_CHANGELOG" >"$CHANGELOG"
}

run_notes() {
  notes_exit_code=0
  notes_output="$(bash "$NOTES_SCRIPT" "$@" 2>&1)" || notes_exit_code=$?
}

test_only_the_requested_section_is_printed() {
  create_sample
  run_notes 1.2.0 "$CHANGELOG"
  assert_equals 0 "$notes_exit_code" "extraction succeeds: ${notes_output}"
  assert_contains "$notes_output" "- First entry." "entries of the section"
  assert_contains "$notes_output" "- A fix." "later subsections of the section"
  assert_not_contains "$notes_output" "Pending entry" "the section above is not included"
  assert_not_contains "$notes_output" "Older entry" "the section below is not included"
  assert_not_contains "$notes_output" "## [1.2.0]" "the heading itself is not repeated"
}

test_blank_lines_are_trimmed_at_the_edges_and_kept_inside() {
  create_sample
  run_notes 1.2.0 "$CHANGELOG"
  assert_equals "### Added" "$(head -1 <<<"$notes_output")" "no leading blank line"
  assert_equals "- A fix." "$(tail -1 <<<"$notes_output")" "no trailing blank line"
  assert_equals "" "$(grep -A1 -x -- '- First entry.' <<<"$notes_output" | sed -n 2p)" "a blank line inside the section is kept"
  assert_equals 1 "$(grep -c -x -- '- Entry after a blank line.' <<<"$notes_output")" "entries after it survive"
}

test_the_last_section_of_the_file_is_found() {
  create_sample
  run_notes 0.8.0 "$CHANGELOG"
  assert_equals 0 "$notes_exit_code" "extraction succeeds"
  assert_contains "$notes_output" "Last section in the file." "the final entry is printed"
}

test_an_undated_section_is_refused() {
  create_sample
  run_notes 1.0.0 "$CHANGELOG"
  assert_equals 1 "$notes_exit_code" "an undated section is not a release"
  assert_contains "$notes_output" "no dated section" "says why"
}

test_an_unknown_version_is_refused() {
  create_sample
  run_notes 9.9.9 "$CHANGELOG"
  assert_equals 1 "$notes_exit_code" "fails"
  assert_contains "$notes_output" "no dated section" "says why"
}

test_a_section_without_entries_is_refused() {
  create_sample
  run_notes 0.9.0 "$CHANGELOG"
  assert_equals 1 "$notes_exit_code" "fails"
  assert_contains "$notes_output" "has no entries" "says why"
}

test_the_version_is_matched_literally() {
  create_sample
  printf '## [1x2x0] - 2026-01-01\n\n- Not the same version.\n' >"$CHANGELOG"
  run_notes 1.2.0 "$CHANGELOG"
  assert_equals 1 "$notes_exit_code" "dots in the version are not wildcards"
  assert_contains "$notes_output" "no dated section" "refused by the dated-section guard itself, not by a later step"
}

test_invalid_versions_are_refused() {
  create_sample
  local version
  for version in "" "1.2" "v1.2.0" "1.2.0-rc1" "1.2.x"; do
    run_notes "$version" "$CHANGELOG"
    assert_equals 1 "$notes_exit_code" "'${version}' is refused"
    assert_contains "$notes_output" "Usage: release-notes.sh" "'${version}' prints the usage"
  done
}

test_a_missing_changelog_is_reported() {
  create_sample
  run_notes 1.2.0 "${SANDBOX}/missing.md"
  assert_equals 1 "$notes_exit_code" "fails"
  assert_contains "$notes_output" "Cannot read the changelog" "says why"
}

run_test test_only_the_requested_section_is_printed
run_test test_blank_lines_are_trimmed_at_the_edges_and_kept_inside
run_test test_the_last_section_of_the_file_is_found
run_test test_an_undated_section_is_refused
run_test test_an_unknown_version_is_refused
run_test test_a_section_without_entries_is_refused
run_test test_the_version_is_matched_literally
run_test test_invalid_versions_are_refused
run_test test_a_missing_changelog_is_reported
finish_tests
