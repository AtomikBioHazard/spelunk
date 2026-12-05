#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Opens the pull request that promotes qa to main, unless one is already open or qa has nothing new.
# Run by the promotion workflow with a personal access token: pull requests opened with the default
# workflow token do not start CI, so the required checks would never run on them.
# Needs GH_TOKEN (the token) and GH_REPO (owner/name) in the environment, and the gh CLI.
set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
readonly SCRIPT_DIRECTORY
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIRECTORY}/../lib/common.sh"

readonly SOURCE_BRANCH="qa"
readonly TARGET_BRANCH="main"
readonly PULL_REQUEST_TITLE="release: promote ${SOURCE_BRANCH} to ${TARGET_BRANCH}"
readonly PULL_REQUEST_BODY="Automated promotion after the QA merge. Merge it with a merge commit once QA is signed off, then tag the release (see docs/RELEASING.md)."

if [[ -z "${GH_TOKEN:-}" ]]; then
  print_error "GH_TOKEN is empty. Add the PROMOTION_TOKEN secret to the repository (see docs/RELEASING.md)."
  exit 1
fi
if [[ -z "${GH_REPO:-}" ]]; then
  print_error "GH_REPO is empty. Set it to owner/name."
  exit 1
fi

open_pull_request="$(gh pr list --base "$TARGET_BRANCH" --head "$SOURCE_BRANCH" --state open --json number --jq '.[0].number // empty')"
if [[ -n "$open_pull_request" ]]; then
  print_step "Pull request #${open_pull_request} is already open"
  exit 0
fi

commits_ahead="$(gh api "repos/${GH_REPO}/compare/${TARGET_BRANCH}...${SOURCE_BRANCH}" --jq '.ahead_by')"
if ((commits_ahead == 0)); then
  print_step "Nothing to promote: ${SOURCE_BRANCH} has no commits ahead of ${TARGET_BRANCH}"
  exit 0
fi

gh pr create --base "$TARGET_BRANCH" --head "$SOURCE_BRANCH" --title "$PULL_REQUEST_TITLE" --body "$PULL_REQUEST_BODY"
print_step "Opened the promotion pull request (${commits_ahead} commit(s) ahead)"
