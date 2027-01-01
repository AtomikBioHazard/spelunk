# Releasing

## One-time repository setup

1. **Branch protection and tag rules.** `develop`, `qa` and `main` require a pull request and the
   checks listed in `.github/required-checks.txt` (`pre-commit`, `shell-tests`, `deb` and
   `gitleaks`), for administrators too, with no force pushes and no deletion; release tags (`v*`)
   cannot be moved or deleted. Apply it with `gh` logged in as the administrator of the repository
   (see `docs/PREREQUISITES.md`):

   ```bash
   scripts/protect-branches.sh --dry-run   # shows what would be sent, changes nothing
   scripts/protect-branches.sh
   ```

   The script takes the repository from the current clone (or `--repository OWNER/NAME`) and is safe
   to run again. Check the result with:

   ```bash
   gh api repos/OWNER/REPO/branches/develop/protection/required_status_checks --jq '.contexts'
   ```

   The names in `.github/required-checks.txt` are the job ids of the workflows: a name that no job
   reports would block every merge. When a pull request adds or renames a workflow job that runs on
   pull requests, it changes that file too (a test fails otherwise). Run the script again after
   that pull request is merged, so that the new check is enforced.
2. **The promotion token.** Create a fine-grained personal access token limited to this repository
   (Pull requests: read and write, Contents: read, Metadata: read) and store it as the secret
   `PROMOTION_TOKEN`:

   ```bash
   gh secret set PROMOTION_TOKEN --repo OWNER/REPO
   ```

   The prompt is hidden, so the value never appears in a file or a terminal log. Never use your
   `gh` login token for this: it is far too powerful. A personal token is needed because pull
   requests opened with the workflow's own token do not start CI, so the required checks would never
   run on the promotion pull request.

## Releasing a version

1. The release task is merged into `develop`: `VERSION` is bumped, `CHANGELOG.md` has a dated
   `## [X.Y.Z] - YYYY-MM-DD` section, and the docs are current.
2. Open a pull request from `develop` to `qa` and merge it with a merge commit.
3. The promotion workflow then opens the pull request from `qa` to `main`. Merge it with a merge
   commit once QA is signed off.
4. Tag the release on `main` and push the tag:

   ```bash
   git switch main && git pull --ff-only
   git tag -a vX.Y.Z -m 'release: vX.Y.Z'
   git push origin vX.Y.Z
   ```

5. The Release workflow verifies the tag, runs the tests, builds the package, checks it with
   lintian and publishes a GitHub Release with the `.deb`, a `SHA256SUMS` file and the notes taken
   from `CHANGELOG.md`.

## What stops a bad release

`scripts/verify-release.sh` runs first and refuses unless all of these hold:

- the tag is exactly `vX.Y.Z` (no pre-release suffixes);
- the version matches the `VERSION` file;
- `CHANGELOG.md` has a dated section with entries for that version;
- the tagged commit is on `main`.

Published tags are immutable. A mistake is fixed by releasing the next patch version, never by
moving a tag.

## If something goes wrong

- **The promotion workflow fails with "GH_TOKEN is empty":** the `PROMOTION_TOKEN` secret is
  missing or has a different name. Secrets cannot be renamed or read back; set it again.
- **The release workflow stops at "Verify the tag may be released":** the message names the rule that
  failed. Fix it on `main` through a normal pull request, then tag the new commit with the next
  version.
- **The release workflow fails after the checks passed** (a runner or network problem, for example):
  the tag cannot be deleted, so re-run the failed workflow from the Actions page or with
  `gh run rerun <run-id> --failed`. The tag and the commit stay the same. Only if the fix needs a
  code change, release the next patch version.
- **A required check never appears on a pull request:** the branch was created before the workflow
  existed. Update the branch from `develop`, or ask Dependabot to recreate its pull request
  (`@dependabot recreate`).
