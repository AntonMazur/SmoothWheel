# Release preparation

The public source repository is https://github.com/AntonMazur/SmoothWheel. SmoothWheel distributes ad-hoc-signed Apple Silicon builds.

## Release handoffs

1. On a preparation request, fetch both branches and review all accumulated changes since the last release and the full `main...develop` diff. If `develop` lacks commits from `main`, synchronize through a separately reviewed PR first. Check the intended scope again after any branch change.
2. Choose the version using the rules below, increment the build in `build.sh` and prepare `CHANGELOG.md`. Deliver any metadata edits through a task PR into `develop`. Stop at its handoff unless explicitly authorized to merge and continue.
3. Once the metadata is present, open a draft `develop` → `main` PR when authorized. Wait for current CI, obtain fresh QA and Reviewer verdicts and apply all [handoff rules](IMPLEMENTATION.md#session-handoffs). Route fixes through `develop` and recheck the promotion. Stop at Ready for Review by default.
4. After a manual merge and a new request, or an explicitly delegated merge with instructions to continue, verify the merged PR and resulting commit on `main`. If the branch advanced, confirm the intended revision before building. Use that exact commit for the candidate, never a PR test merge.
5. Run independent QA and Reviewer checks on the exact candidate and full release delta. Report both verdicts, version, build, commit, CI, artifacts, SHA-256 verification and outstanding physical checks. Require two fresh PASS verdicts and separate owner approval for those bytes before publishing to GitHub or updating Homebrew and the website. A rebuild invalidates the prior reviews and approval.

## Versioning

- Increment `X` in `X.Y.N` for a major product milestone or breaking change. Reset `Y` and `N` to zero.
- Increment `Y` for a compatible feature update and reset `N` to zero. Saved presets move `0.3.17` to `0.4.0`.
- Increment `N` for fixes and small refinements, such as `0.4.0` to `0.4.1`.

Use `X.Y.N` for the app's `CFBundleShortVersionString`, the changelog and the Homebrew cask. Use `vX.Y.N` for the Git tag. Increment the internal `CFBundleVersion` in `build.sh` independently for each release build.

## Release checks

Run `./scripts/test.sh`, `./build.sh`, and `./scripts/package-source.sh`. Validate the supported hardware, target apps, exclusions, shortcuts, sleep/wake, and permission changes. Verify the oldest supported macOS and build/test Intel separately before claiming support.

Recommended production signing uses a stable Developer ID, hardened runtime, notarization, and stapling. The current release retains the existing ad-hoc distribution and states its limitations explicitly; an Apple Development certificate is not a Developer ID distribution identity. Upload the resulting ZIP as a GitHub Release asset and update the separately maintained website download together. No public binary release is created merely by pushing this repository.

## Homebrew distribution

The [developer-maintained tap](https://github.com/AntonMazur/homebrew-tap) installs the versioned GitHub release ZIP. For every release, update `version` and `sha256` in its `Casks/smoothwheel.rb` after verifying the uploaded asset. Keep existing release assets unchanged so installed casks remain reproducible. Validate the cask metadata and checksum, then check a fresh install and upgrade before updating installation claims.

Keep the architecture, minimum macOS, signing status, and first-launch caveats consistent with the actual artifact. User steps are in [INSTALL.md](INSTALL.md).


## Release evidence

Run `./scripts/measure-engine.sh` as well as the functional/UI checks. Export the public allowlist with `python3 scripts/export-public-metrics.py --version <version>`. Add `--runtime-report <local-report.json>` when a matching physical-wheel session is available. Review `docs/metrics/v<version>.json` before publication. The export includes aggregate timings, coverage and methodology. It excludes raw app routing, PIDs, note contents, recordings, credentials and local paths. Keep the source session immutable while preparing the release. Compare performance only across matched runs.

Publish the verified app ZIP, source ZIP, aggregate metrics JSON and SHA-256 manifest at an immutable version tag. Check the uploaded asset hash, update the Homebrew cask’s version/checksum and the separately maintained website download, and verify both public download paths. Preserve older release assets.

## Read-only candidate rehearsal

Confirm that the reviewed version, build and first changelog heading are already present on the merged revision. Dispatch **Prepare release candidate** on main with the exact full SHA and unused X.Y.Z. The workflow has read-only repository access. It creates no tags or releases. The local equivalent requires a clean full checkout with current tags on an Apple Silicon Mac running macOS 26.

```sh
set -e
version=0.5.1  # replace with the reviewed, untagged version
revision=$(git rev-parse HEAD)
python3 scripts/verify-release.py "$version" "$revision" --preflight
python3 scripts/ci.py
python3 scripts/verify-release.py "$version" "$revision"
```

Use a fresh checkout for a new rehearsal. An existing candidate is never overwritten. The scripts compare the version and build to the latest numeric release tag in the checkout, check the extracted app and its ad-hoc signature, verify tracked source contents and stage aggregate metrics. Source packaging excludes local plans except the template. Review all tracked public inputs before inclusion. The ZIP, source ZIP, versioned JSON and SHA256SUMS appear in `artifacts/candidate/` only after verification. The separate `artifacts/release-check.json` identifies the revision and hashes. Review the archive and metrics before any distribution. This rehearsal does not establish notarization, first launch, physical-wheel validation or Homebrew installation and upgrade behavior.

Publication still needs explicit authorization. Recheck remote tag availability and the reviewed hashes before promoting the same bytes. Verify downloaded assets before coordinating the tap and site. If a downstream step fails, preserve the published assets and resume the incomplete steps only.

## PR validation

Run `python3 -B .github/test_release_policy.py` to exercise the release rules. The required macos job checks the merged changelog against build.sh and the PR base. It rejects a promotion without a higher version and build, a stale develop or a different source branch or repository. Synchronize main through a separate ci/sync-main task PR, preserving merge ancestry. Reviewers check whether the chosen level fits the change. No tag or artifact is published by this check.
