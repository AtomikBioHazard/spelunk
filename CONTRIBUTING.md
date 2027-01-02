# Contributing

Thanks for helping. For anything bigger than a small fix, open an issue first, so the approach can
be agreed before you write code. To use spelunk, see `README.md`.

- Set up a development machine, build, lint and test: `docs/DEVELOPMENT.md`.
- How the parts fit together: `docs/ARCHITECTURE.md`.
- How a release is made (maintainers): `docs/RELEASING.md`.

## Branches and pull requests

- `develop` is the default branch. Start every branch from it and open the pull request against it.
- `qa` and `main` only receive promotions (`develop` to `qa` to `main`); nobody commits to them.
- One logical change per pull request. Put `Closes #N` in its description, add it to the milestone
  of the issue, and update `CHANGELOG.md` (under Unreleased) and the docs the change affects.
- A pull request can be merged when its checks pass: `pre-commit`, `shell-tests`, `deb` and
  `gitleaks` (the list is `.github/required-checks.txt`). The rules apply to administrators too,
  and force pushes are blocked.

How a pull request is merged depends on what it is:

| Pull request | Merge method | Why |
|---|---|---|
| a feature or fix into `develop` | Rebase and merge | keeps the atomic commits |
| `develop` into `qa`, `qa` into `main` | merge commit | a promotion is one event |
| a Dependabot update | squash, title only | GitHub adds attribution trailers to it |

## Commits

- Atomic: one concern per commit, so that any commit can be cherry-picked on its own. A feature and
  its tests may share a commit.
- A [Conventional Commits](https://www.conventionalcommits.org/) message on **a single line, with no
  body**: `type: what changed`. The types are `feat`, `fix`, `docs`, `style`, `refactor`, `perf`,
  `test`, `build`, `ci`, `chore` and `revert`.
- Put the message in single quotes: `git commit -m 'fix: keep the indexer running'`. In double
  quotes, bash treats a `!` (as in `Pop!_OS`) as history expansion and fails.
- The exception is a Dependabot squash merge: GitHub adds attribution trailers to its message, and
  Dependabot pull requests are exempt from the commit-message check for that reason, and in any
  other pull request (a promotion, for one) its commits are judged on their subject line only.

Both rules are enforced twice: locally by hooks, and in CI on every commit of a pull request.
`--no-verify` only skips the local check.

## Code standards

- Early returns and guard clauses instead of nesting.
- A dictionary instead of a chain of `if` or `case` branches.
- Every error is shown to the user, with what went wrong and what to do about it; nothing fails
  silently.
- Each function does one thing. Shared code lives in `lib/`: do not copy it.
- No hardcoded values or magic numbers: use a named constant. Names say what the thing is, and
  messages are extracted, not scattered inside logic.
- No technical debt: if something cannot be done now, open an issue for it.
- Every shell and Python file starts with an `SPDX-License-Identifier: MIT` line.
- **No lint suppressions of any kind** (`# noqa`, `# shellcheck disable`, per-file ignores): fix the
  code. A hook rejects them.
- Quote the keys of associative arrays in shell: `shfmt` corrupts unquoted ones.

## Tests

Every change ships with tests, and `tests/run.sh` must pass. The conventions:

- Shell tests use `tests/lib/harness.sh`: external tools are stubbed and each test runs in a
  temporary home, so a test never touches your real `~/.recoll` or your accounts.
- An assertion must be able to fail. Check the specific reason a guard fires (its message), not only
  the exit code, and check that your test fails when you break the code on purpose.
- Workflows and release logic are tried in a throwaway private repository before they are merged.

Run the checks before you push: `pre-commit run --all-files` and `bash tests/run.sh`.

## Dependencies and supply chain

Actions, hooks and tools are pinned by commit SHA or checksum, and Dependabot proposes updates after
a 14-day cooldown. Do not bump a pin by hand without checking what changed. Check the licence of any
third-party code, and what data it sends anywhere, before adding it.

## Security

Never commit a secret. If you find a security problem, do not open a public issue: email the
maintainer at atomikbiohazard@gmail.com.

## Licence

By contributing you agree that your work is released under the MIT licence (`LICENSE`).
