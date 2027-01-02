# Changelog

All notable changes to this project are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versioning: [SemVer](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2027-01-01

### Added

- Development dependency installer (`scripts/install-dev-deps.sh`) and development documentation.
- Linting and policy checks through pre-commit (ruff, ShellCheck, shfmt, actionlint, file hygiene, SPDX headers, no lint suppressions, commit message rules), enforced locally and by the Lint workflow in CI.
- Shared shell helpers in `lib/common.sh`.
- Dependabot configuration for GitHub Actions and pre-commit hooks, with a 14-day cooldown.
- `spelunk-setup` command and Recoll configuration template.
- Shell test suite (`tests/run.sh`) and a Test workflow in CI.
- Architecture document describing the installed layout.
- Launcher plugin: `in: <words>` full-text search through Recoll.
- Protocol tests for the plugin, using a fake Recoll module.
- `.deb` package build (`scripts/build-deb.sh`): reproducible, lintian-clean, with a man page and a Debian changelog converted from `CHANGELOG.md`.
- Package workflow that builds and lints the `.deb` on every pull request and uploads it as an artifact.
- Tests for the package and for the dependency installer.
- Release pipeline: a promotion workflow that opens the `qa` to `main` pull request, and a Release workflow that verifies the tag, runs the tests, builds and lints the package and publishes a GitHub Release with the `.deb`, checksums and notes from the changelog.
- Secrets workflow: a full-history scan with gitleaks.
- `scripts/run-gitleaks.sh` with tests: the same scan locally or in CI, refusing an image that is not pinned by tag and digest.
- `scripts/protect-branches.sh` with tests: applies the branch protection and the immutable release tags to a repository, with `--dry-run`. The required checks live in `.github/required-checks.txt`, and a test keeps them equal to the workflow job ids.
- Release scripts with tests: `release-notes.sh`, `verify-release.sh`, `open-promotion-pr.sh` and `check-commit-messages.sh`.
- Release runbook (`docs/RELEASING.md`) and a description of the CI workflows in `docs/ARCHITECTURE.md`.
- `spelunk-setup` warns when an existing autostart entry does not run the indexer with `-x`, because the indexer then exits on its own on Wayland.
- Hook pin check (`scripts/check-hook-pins.sh`) with tests, run by the Lint workflow: every hook must be pinned by a full commit SHA whose `# frozen:` tag still points at it.
- User guide (`README.md`): requirements, install, use, what is indexed, security, troubleshooting and uninstall. It is the only document the package ships.
- Contributing guide (`CONTRIBUTING.md`): branch flow, merge methods, commit rules and code standards.
- Documentation tests (`tests/test_documentation.sh`): the shipped README names no repository path and has no relative link, and the developer documents name only files that exist.

### Changed

- The developer documentation moved from `docs/PREREQUISITES.md` to `docs/DEVELOPMENT.md` and is no longer shipped: the package documents itself through `README.md`, and the security warning of `spelunk-setup` points there.
- The installer and the package dependencies read the runtime package list from one file, `packaging/runtime-packages.txt`.
- The `spelunk-setup` security warning names the documentation path of the installed package.
- Pre-commit hooks are pinned by commit SHA with the tag kept in a `# frozen:` comment; Dependabot updates both together.
- The gitleaks scanner is pinned in `tools/gitleaks/Dockerfile` and updated by Dependabot, replacing a checksum-pinned download that could only be updated by hand.
- Commit messages are checked by a tested script instead of inline workflow code, and the Dependabot exemption follows the author of the pull request, not the actor of the last push. Commits authored by Dependabot are judged on their subject line only, so promotion pull requests that contain them pass.
- `spelunk-setup` no longer feeds `grep -q` through a pipe (ShellCheck 0.12, SC2337): a valid autostart entry could be reported as missing `-x` when more output followed its first `Exec` line. The test harness copies with the portable `cp -R`.

### Security

- Prerequisites document the secret exclusions and index protections required before indexing a home directory.
- Private-key detection hook and gitignore patterns for common secret files.
- Lint workflow pinned to a commit SHA and limited to a read-only token.
- `spelunk-setup` refuses to run as root, keeps its directories private and warns when an existing Recoll configuration would index hidden files.
- The Recoll template excludes hidden entries and secret-bearing files, verified against a real index.
- The package post-install script never touches home directories.
- A release can only be published from a plain `vX.Y.Z` tag on `main` whose version matches `VERSION` and whose changelog section is dated.
- The Release workflow has write access only in its publishing job, and every workflow action is pinned to a commit SHA.
- Secret scanning uses the official open-source gitleaks image, pinned by tag and digest, not a commercially licensed action.
- Hooks can no longer change through a tag moved upstream, and a pin whose comment does not match its commit fails CI.
