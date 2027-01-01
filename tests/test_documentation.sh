#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tests for the documentation. README.md is shipped in the package, so it must make sense on an
# installed system: no repository paths, no relative links. The developer documents must not point
# at files that do not exist (a renamed or removed file leaves stale references behind).
set -euo pipefail

# shellcheck source=lib/harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

readonly SHIPPED_README="${REPO_ROOT}/README.md"
readonly REPOSITORY_DIRECTORIES='docs|scripts|tests|packaging|plugin|bin|lib|data|tools|\.github'
readonly ABSOLUTE_LINK_PREFIX="https://"

# Prints every repository path written in the text of a markdown file (such as docs/x.md). An
# installed path such as /usr/lib/spelunk/data/x is not one: a path preceded by a slash is skipped.
repository_paths_in() {
  grep -oP "(?<![/\w.~-])(${REPOSITORY_DIRECTORIES})/[\w./-]*[\w]" "$1" || true
}

# Prints the target of every markdown link in a file.
link_targets_in() {
  grep -oP '\]\(\K[^)]+' "$1" || true
}

# Prints the repository paths and the root documents a file names between backticks.
named_files_in() {
  grep -oP "\`\K((${REPOSITORY_DIRECTORIES})/[\w./-]*[\w]|[A-Z][A-Z_]+\.md)(?=\`)" "$1" || true
}

# Prints the documents that describe the repository, one per line, relative to its root.
developer_documents() {
  (cd "$REPO_ROOT" && printf '%s\n' README.md CONTRIBUTING.md docs/*.md)
}

create_sandbox_file() {
  SANDBOX="$(mktemp -d)"
  trap 'rm -rf "$SANDBOX"' EXIT
  SAMPLE="${SANDBOX}/sample.md"
  cat >"$SAMPLE"
}

test_the_shipped_readme_names_no_repository_path() {
  assert_equals "" "$(repository_paths_in "$SHIPPED_README")" "README.md is installed on machines that have no repository"
}

test_the_shipped_readme_links_only_to_absolute_addresses() {
  local target
  while IFS= read -r target; do
    case "$target" in
      "${ABSOLUTE_LINK_PREFIX}"*) ;;
      *) fail_test "README.md links to '${target}', which does not exist on an installed system" ;;
    esac
  done < <(link_targets_in "$SHIPPED_README")
}

test_every_relative_link_in_the_documents_resolves() {
  local document target path
  while IFS= read -r document; do
    while IFS= read -r target; do
      case "$target" in
        "${ABSOLUTE_LINK_PREFIX}"* | mailto:* | "#"*) continue ;;
      esac
      path="${REPO_ROOT}/$(dirname "$document")/${target%%#*}"
      assert_file_exists "$path" "${document} links to ${target}"
    done < <(link_targets_in "${REPO_ROOT}/${document}")
  done < <(developer_documents)
}

test_every_file_the_documents_name_exists() {
  local document named
  while IFS= read -r document; do
    while IFS= read -r named; do
      assert_file_exists "${REPO_ROOT}/${named}" "${document} names ${named}"
    done < <(named_files_in "${REPO_ROOT}/${document}")
  done < <(developer_documents)
}

test_the_documents_checked_exist() {
  local document count=0
  while IFS= read -r document; do
    assert_file_exists "${REPO_ROOT}/${document}" "the document list names ${document}"
    count=$((count + 1))
  done < <(developer_documents)
  if ((count < 5)); then
    fail_test "only ${count} documents are checked: the list no longer matches the repository"
  fi
}

test_a_repository_path_in_text_is_found_but_an_installed_path_is_not() {
  create_sandbox_file <<'TEXT'
See `docs/DEVELOPMENT.md` and scripts/build-deb.sh, or /usr/lib/spelunk/data/x and ~/.local/share/pop-launcher/plugins/.
TEXT
  assert_equals "docs/DEVELOPMENT.md
scripts/build-deb.sh" "$(repository_paths_in "$SAMPLE")" "only repository paths"
}

test_links_and_named_files_are_extracted() {
  create_sandbox_file <<'TEXT'
A [link](docs/X.md#part) and [site](https://example.test/a), `scripts/run.sh`, `CONTRIBUTING.md`, `not/a/repository/path` and `tests/*.sh`.
TEXT
  assert_equals "docs/X.md#part
https://example.test/a" "$(link_targets_in "$SAMPLE")" "both link targets"
  assert_equals "scripts/run.sh
CONTRIBUTING.md" "$(named_files_in "$SAMPLE")" "only files that belong to the repository, no wildcard"
}

run_test test_the_shipped_readme_names_no_repository_path
run_test test_the_shipped_readme_links_only_to_absolute_addresses
run_test test_every_relative_link_in_the_documents_resolves
run_test test_every_file_the_documents_name_exists
run_test test_the_documents_checked_exist
run_test test_a_repository_path_in_text_is_found_but_an_installed_path_is_not
run_test test_links_and_named_files_are_extracted
finish_tests
