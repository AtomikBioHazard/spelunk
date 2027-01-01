# Architecture

## Installed layout

The repository tree is installed as-is, so every script finds its siblings relative to its own
resolved path and runs identically from a checkout and from the installed package.

| Repository | Installed |
|---|---|
| `bin/spelunk-setup.sh` | `/usr/lib/spelunk/bin/spelunk-setup.sh`, linked as `/usr/bin/spelunk-setup` |
| `lib/` | `/usr/lib/spelunk/lib/` |
| `data/` | `/usr/lib/spelunk/data/` |
| `plugin/` | `/usr/lib/pop-launcher/plugins/spelunk/` |
| `packaging/spelunk-setup.1` | `/usr/share/man/man1/spelunk-setup.1.gz` |
| `README.md` | `/usr/share/doc/spelunk/README.md` |
| `LICENSE` | `/usr/share/doc/spelunk/copyright` |
| `CHANGELOG.md` | `/usr/share/doc/spelunk/changelog.gz`, converted to Debian format (see below) |

Scripts resolve symlinks (`readlink -f`) before locating `../lib` and `../data`. Keep that when
adding scripts, and update this table whenever the layout changes.

**Documentation is split by reader.** `README.md` is the user guide and the only document the package
ships, so it must not mention repository paths such as `docs/` or `scripts/` (it gives installed
paths instead) or link to files by relative path; `tests/test_documentation.sh` enforces both.
`CONTRIBUTING.md` and everything in `docs/` are for developers and stay in the repository.

## Package build

`scripts/build-deb.sh` builds the `.deb`. What goes into the package is one dictionary,
`INSTALLED_FILES`, in that script: each line maps a path inside the package to its mode and its
source in the repository, so adding a file to the package is adding a line. The test
`tests/test_deb_package.sh` holds its own copy of the expected layout and fails on any difference.

- **Dependencies** come from `packaging/runtime-packages.txt`, the same list the installer uses.
- **Changelog:** Debian requires its own format, so `packaging/changelog-to-debian.awk` converts the
  section of `CHANGELOG.md` for the version being built (the Unreleased section when no dated
  section exists). `CHANGELOG.md` stays the only changelog.
- **Reproducible:** file timestamps and the changelog date are clamped to the date of the last
  commit, so the same commit always gives byte-identical packages.
- **Post-install script** (`packaging/postinst.sh`) only prints the next step. A system package
  must not change per-user state, so everything per user is done by `spelunk-setup`.
- **Quality gate:** lintian must report nothing, and no lintian override is allowed, in the same
  way no lint suppression is.

## Launcher plugin

`plugin/` is a pop-launcher plugin (`plugin.ron` plus `search_bridge.py`) that answers `in: <words>`
with Recoll results. It speaks pop-launcher's JSON-lines protocol on stdin and stdout:

| Request | Response |
|---|---|
| `{"Search": "in: hermes"}` | one `{"Append": {...}}` line per result (at most 8), then `"Finished"` |
| `{"Activate": <id>}` | opens the result with `xdg-open`, then `"Close"` |
| `"Exit"` | the plugin stops |

Every search ends with `Finished`, even when it fails, so the launcher is never left waiting. Any
other request is ignored. Queries shorter than two characters return no results.

The first version writes errors to `~/.cache/recoll-launcher.log` instead of showing them in the
launcher. Showing them is planned for v0.2.0 (issue #17), together with the module refactor.

`tests/test_plugin_protocol.sh` runs the real plugin against a fake `recoll` module, so the protocol
is tested without an index or a desktop.

## Continuous integration and release

The first four workflows run on pull requests and on pushes to `develop`, `qa` and `main`; branch
protection requires the check named in the table. The required checks are listed in
`.github/required-checks.txt`, and `tests/test_protect_branches.sh` keeps that list equal to the job
ids of the workflows that run on pull requests.

| Workflow | Required check | What it does |
|---|---|---|
| Lint | `pre-commit` | all pre-commit hooks, the commit messages of a pull request, and the hook pin check |
| Test | `shell-tests` | `tests/run.sh` |
| Package | `deb` | builds the `.deb`, checks it with lintian, uploads it as an artifact |
| Secrets | `gitleaks` | scans the full git history with the official gitleaks image, pinned by digest |
| Promote qa to main | none | after a push to `qa`, opens the `qa` to `main` pull request |
| Release | none | on a `vX.Y.Z` tag: verify, test, build, lintian, publish the GitHub Release |

The workflows are thin: the logic lives in scripts that are tested like any other code.

| Script | Used by | Decides |
|---|---|---|
| `scripts/check-commit-messages.sh` | Lint | runs the commit-message hooks on every non-merge commit of a pull request |
| `scripts/run-gitleaks.sh` | Secrets | scans the full history with the pinned image; refuses an image not pinned by tag and digest |
| `scripts/check-hook-pins.sh` | Lint | whether every hook is pinned by a full commit SHA that matches its `# frozen:` tag |
| `scripts/open-promotion-pr.sh` | Promote qa to main | opens the pull request unless one is open or `qa` has nothing new |
| `scripts/verify-release.sh` | Release | whether a tag may be released (see `docs/RELEASING.md`) |
| `scripts/release-notes.sh` | Release | extracts the dated changelog section used as the release notes |
| `scripts/protect-branches.sh` | the maintainer, once | applies the branch protection and the immutable release tags (see `docs/RELEASING.md`) |

Dependabot pull requests are exempt from the commit-message check because their commits carry
release notes in the body. The exemption follows the author of the pull request, which never
changes, not the actor of the last push, which does.

Secret scanning runs the official open-source gitleaks image instead of gitleaks-action, which is
under a commercial licence and sends the repository owner and name to a licence service. The image
is pinned by tag and digest in `tools/gitleaks/Dockerfile`, a version manifest that is never built:
Dependabot's docker ecosystem updates the tag and the digest together, after its 14-day cooldown, and
`scripts/run-gitleaks.sh` refuses an image that is not pinned by both. The release procedure is in `docs/RELEASING.md`.
