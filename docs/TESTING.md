# Testing and measurement

Run on macOS with Xcode 16+ (Swift Testing). CI is pinned to macOS 26 for image baselines. No tests install an event tap, change Accessibility permission, modify the user's preferences, or post global input. Tests use local Quartz packets and isolated preferences. AppKit snapshot tests briefly order test windows off screen, then close them.

```sh
./scripts/test.sh
./scripts/measure-engine.sh
./build.sh
```

`test.sh` runs the functional suite, exports clean-run LLVM coverage, checks coverage floors, and validates generated tokens and semantic contrast. It enables UI snapshots automatically on macOS 26. Other OS versions skip the macOS 26 image baselines; CI provides the full check. Generated reports and images live in `artifacts/` and are ignored by Git. The default functional group runs sequentially because concurrent AppKit tests have produced a premature Swift 6 runner exit with a truncated JUnit report. The isolated routing and diagnostics group still runs concurrently. Functional and UI tests run in separate processes so synchronous image rendering cannot starve display-clock integration tests. Each native motion test runs in its own process to isolate AppKit window and animation teardown. All their profiles are collected and merged. Swift Testing writes separate JUnit reports (the runner may add `-swift-testing` to the filename). CI uploads evidence even after failure.

## Behavioral regressions

`SmoothWheelAppCore` contains the same coordinator and UI used by the executable. Tests invoke the production `handle` and `tick` paths with injected target ownership, virtual time and a captured posting closure. They do not maintain a second scrolling implementation.

Annotated-recipient regressions reproduce an excluded chat switching to a windowed messenger and system overlay without an input pause, despite stale/missing AX results. They also check immediate exclusion on return, cancellation on pointer delivery to another process, and safe handling of unregistered process IDs.

The background-renderer regression compares actual emitted direction and distance for a sidebar and a registered document service. The default registry observes the workspace’s KVO-compliant running-app array, including background entries omitted by normal launch notifications. The physical Notes reference confirms that the real PaperKit process entered the cache; the registered-recipient unit test alone does not prove macOS lifecycle notification delivery.

The routing/frame golden checks native event identity and unchanged fields, excluded ChatGPT-like windows, system overlays, ordinary windowed messengers, unresolved targets, a late lookup within a native burst, and exact smoothed distance. Separate coordinator tests verify target-boundary cancellation, click/key/modifier interruption, continuous and synthetic passthrough, and suspension without a stale momentum jump. Resolver integration deliberately blocks a worker while the real display clock emits production frames, then invalidates the target and verifies native-burst continuity after completion. Resolver tests cover stale generations and transient failures. Existing motion/event tests cover reversal, both axes, distance conservation, frame rates, native AppKit scrolling, allocation failures, and the final landing.

Diagnostics tests exercise the asynchronous writer, coalesced flush requests, counters, per-owner routing, and latency percentiles. `Tests/SmoothWheelAppCoreTests/Fixtures/0.3.15-live-diagnostics.json` and `0.3.16-live-diagnostics.json` preserve physical-wheel runs as historical measurement references. The latter includes OS-assigned destination counts and the confirmed immediate Telegram transition. These published references retain aggregate metrics only; app-usage lists and process IDs are omitted. They are **not** input recordings or automated performance baselines.

Per-app tests compare exact two-axis output sequences for four recipients at 60 and 120 Hz against equivalent global settings. They write totals and frame counts to `artifacts/tests/per-app-replay.json`. Additional checks cover a mid-glide switch, a preset-only resolver, legacy exclusions, missing and malformed references, the active-app submenu and settings interactions.

## Snapshot review

Ten real AppKit content states cover paused and active scrolling, both appearances, empty and populated per-app rules, the add dialog, and the playground. Each has a PNG and a JSON snapshot of visible control labels, values and bounds. The JSON also checks that the window supports the native close control; PNGs cover content, not the OS titlebar. The decorative background is explicitly enabled by the snapshot fixture, so a runner’s Reduce Transparency setting cannot silently change its appearance. Production still reads the user’s Reduce Transparency and Increase Contrast preferences. Blank or uniform captures fail before comparison. Raster comparison permits up to 1% changed pixels above a 12/255 channel delta and at most 1/255 mean channel error. Layout/text JSON comparisons are exact.

Saved presets add 24 captures. The previous preset alert, full library fallback and selected previous preset add six more across light and dark appearances, for 40 total states. The offscreen AppKit fixture also exercises alert dismissal, focus restoration, inactive windows, page changes and reopening. `PreviousPresetTests` covers exact prior values, both directions, interrupted migration, duplicate names, storage limits, existing selections, invalid data and write failures.

Both appearances cover the empty, selected, keyboard-focused, and modified picker, the save form, invalid name and successful save result, rename, the in-window Delete panel, the standalone manager with two or zero records, and action hover. Tests check choice-row heights and caption alignment, a distinct keyboard focus cue, name-only choices, the manager's positioning and navigation, cancellation, the separate active and management selections, 50-record scrolling, and unreadable-library fallback. The confirmation regression attempts four underlying manager actions and checks that the original selection and preferences survive Cancel. Return cancels from the initial focus, so keyboard confirmation requires moving focus to Delete first.

`SettingsMotionTests` exercises production AppKit transitions. It repeats 200 rapid panel round trips, 100 Rename round trips, and 100 switch state changes. It tests failed Enable and unchanged refreshes, and checks that only the current panel can take focus or pointer input. It also checks Reduce Motion, a 50-record picker, the 0 pt window height change, and scroll-anchor retention.

### Transition frames

`SettingsFrameTests` advances the live AppKit window's Core Animation presentation tree in 8.33 ms steps (120 Hz) through opening and cancelling Save, inserting a preset, deleting a preset, and opening and cancelling Rename. It runs these flows in both appearances. A test layer confirms that each requested time committed before the test inspects the presented frame. The first, middle, and last sampled PNGs for each transition are written to `artifacts/tests/transition-frames/`. Measurements are recorded by appearance in `artifacts/tests/saved-presets-results.json`.

| Regression | Failure condition |
| --- | --- |
| Sliders or settings showing through panel swaps | Background marker signal exceeds 12 on an 8-bit channel scale. The uncovered calibration must exceed 200. |
| Overlapping form and picker text | Outgoing panel content remains visible in a sampled frame. |
| Blank rectangle over the first Save form | Heading contrast falls by more than 12 code values from its final sampled frame. |
| Saved row rising or deleted row jumping | A saved row moves more than 0.5 pt, or the departing row or unaffected neighbor moves more than 0.5 pt from its original position. |
| Fades briefly reversing or snapping | First or last opacity falls outside the expected range, or consecutive samples reverse the fade by more than 0.01. |
| Active checkmark flashing during Rename | Any sampled frame hides or dims the checkmark. |

The sampled clock tests animation composition and geometry. Display scheduling and missed hardware frames still require an on-screen capture.

A mismatch saves actual, expected, red difference images, and comparison statistics in `artifacts/tests/`. Inspect those and the JSON before changing a baseline. Baseline recording is explicit and forbidden when `CI` is set:

```sh
SMOOTHWHEEL_UI_SNAPSHOTS=1 SMOOTHWHEEL_RECORD_SNAPSHOTS=1 ./scripts/test.sh
```

Review the changed files under `Tests/SmoothWheelAppCoreTests/Snapshots/` before committing. Never automatically accept a CI image mismatch. OS font/raster changes can require a reviewed new baseline; they are not grounds to loosen the threshold silently. The full snapshot check currently targets macOS 26 on Apple Silicon.

## Coverage floors

`artifacts/coverage/llvm.json` contains per-line LLVM data; `summary.json` lists every production file and module, and `summary.md` is attached to CI. Raw profiles are deleted before each run, so old coverage cannot make a failing or filtered run appear complete. All test-bundle profiles and binaries are merged; SwiftPM versions can otherwise export only the final bundle.

Minimum production line coverage is 90% for ScrollCore, 85% for ScrollEvents, 75% for ScrollTiming, and 60% for ScrollEngine.swift. The UI, diagnostics, delegate and executable entry point remain visible in the report without an inflated whole-project coverage claim. An unlinked source is counted as uncovered using its source-line count because LLVM has no executable-line map for it. Coverage is a gap detector, not proof that every branch, input combination or OS integration works.

SavedScrollPreset.swift and SavedPresetStore.swift each have an additional 90% line-coverage gate. Saved-preset acceptance results are written to `artifacts/tests/saved-presets-results.json` and cleared before a full run. Tests use 50 records across five reloads, numeric/name validation cases, exact preserved data for malformed/future storage, and the production application/cancellation path.

## Timing budgets

`measure-engine.sh` builds **release mode without coverage** and times the real coordinator on 5,000 measured inputs on each of the native, smoothed, assigned-preset and background-renderer paths, after 200 warmup inputs per path. It also times 1,250 frame-emission calls. The production recipient registry performs cached PID lookups. Background AX discovery is replaced by deterministic ownership and is outside the timed path. The virtual input cadence is 500 Hz with a tick every four inputs. Input objects are created before timing; output is captured locally. It emits p50/p95/maximum milliseconds to `artifacts/performance/callbacks.json`.

`check-performance.py` fails if any path has fewer than 1,000 samples or exceeds a 2 ms p95 budget. This is a broad regression guard against blocking work, not a claim that 2 ms is normal. Maximums are reported without a hard gate because scheduling pauses can distort a microbenchmark. The existing `benchmark-scroll.sh` and `benchmark-display-selection.sh` remain component benchmarks. Do not compare debug/coverage times to optimized measurements.

The same release-mode script also measures 1,000 preset applications after 100 warmups with 50 stored records, alternating two records through the real coordinator and isolated UserDefaults. Its p95 budget is 10 ms. `artifacts/performance/saved-presets.json` records p50/p95/maximum milliseconds and workload details. This measures synchronous configuration/persistence work; UI rendering, eventual preferences-disk flushing, global event posting, background probes, frame intervals, and other apps' rendering are outside this measurement.

## Live validation boundary

These checks cannot prove the content rendering quality of Gmail, Telegram or a macOS popover. Real AX ownership discovery, Accessibility approval, event-tap installation, global posting, OS display scheduling, and another application's rendering still require a physical-wheel check. Automated resolver tests inject ownership because they must not depend on private windows, permissions, or the installed apps on a CI runner.

For an engine change: keep one mouse utility active, fix speed/smoothing/zoom, test native scrolling inside an excluded app, the system Applications overlay above it, and an overlapping windowed app. Collect opt-in diagnostics and note the exact app/OS/mouse plus any visual symptom. Report input callback latency, background probe duration and frame gaps separately. A long background probe is not a blocked input callback; emission pacing is not external-app FPS. Do not turn a successful replay or high coverage percentage into a claim that the physical issue is fixed.

### First scroll output

Opt-in diagnostics report `firstOutput` (count, p95Ms, maximumMs) from the routing timestamp of a new glide to the tick producing its first nonzero packet. Compare it with `firstTick` because integer rounding can leave initial ticks silent. This excludes delivery and rendering in the receiving app. A reversal within a running glide does not start another sample. Use the production landing replay for reversal timing.

The distributions also include nearest-rank `p99Ms`. `reversalLatency` measures time from an active axis reversal to its first moving packet (the longer wait if both axes reverse and resume together). `maximumDistanceErrorPoints` records the largest absolute remaining rounding credit across axes when a glide stops, excluding cancelled motion and distance beyond the backlog cap. Use the burst replays to check accumulated distance.

`displayLinkStarts` counts new display links, excluding resumes and the macOS 13 timer. `frameJitter` measures absolute deviation of active tick intervals from the nominal display period. `estimatedMissedFrames` counts extra nominal periods rounded to the nearest refresh over the same first 20,000 active intervals. Adaptive refresh can contribute to both values. Neither measures frames rendered by other applications.

## Automation checks

Use a clean checkout on macOS 26. Run `python3 scripts/tests/test_automation.py` for tooling tests or `python3 scripts/ci.py` to reproduce the full job. The latter replaces generated reports and the local build ZIP. It sets CI mode and disables snapshot recording. It runs tooling, Swift tests, optimized measurements and the release build in sequence even if an earlier stage fails. Any failed stage or missing required output fails the job. Inspect `artifacts/stages.json` and the corresponding XML, coverage, snapshot and measurement reports.

[Build and test](../.github/workflows/ci.yml) runs one full macOS job on the test merge when a pull request opens, reopens or receives new commits. A push alone starts no build. For example, merging a task into develop triggers a single build for an open develop → main PR. Without an open PR there is no automatic post-merge build. Use the [candidate workflow](RELEASE.md#read-only-candidate-rehearsal) to verify the actual main commit before release.

Locally, `scripts/ci.py --base <sha>` can limit checks to the diff and local links for changes confined to README.md, CONTRIBUTING.md and Markdown under docs/. The link check covers inline relative Markdown links, excluding anchors. Unknown paths trigger all checks. Superseded PR jobs cancel. The job keeps test evidence for 14 days. Both protected branches require the `macos` check. See the [delivery sequence](IMPLEMENTATION.md#default-sequence) for agent reviews.

The three resolver tests, the blocked-lookup frame test and the diagnostics writer test run together in a dedicated process. This keeps synchronous AppKit fixtures off their main run loop. CI requires each of the five tests exactly once in the routing report and rejects duplicates in the functional report. Their profiles join the coverage merge and their report contributes to the functional count. The old and new targets overlap in the stale-result test, so pointer containment alone cannot pass it. For repeated focused checks use the following command after a full build.

```sh
swift test --disable-sandbox --build-system native --manifest-cache local --scratch-path .build-coverage --enable-code-coverage --skip-build --filter "$(python3 -c 'from scripts.ci import ISOLATED_TESTS; print("|".join(ISOLATED_TESTS))')"
```

For a new change run `./scripts/plan.sh scroll-fix` and then `./scripts/plan.sh --check docs/plans/YYYY-MM-DD-scroll-fix.md` with the created filename. The validator checks required sections and nonempty criteria fields. Record actual approval separately. Use the PR template to summarize the decision, evidence and remaining work.


### Display-independent snapshot fixture

Use `./scripts/test.sh` for the reviewed 560 × 660 point window captures. The snapshot process alone runs with a macOS sandbox profile that denies the active WindowServer connection. This keeps display-dependent pixel alignment out of the one-pixel-per-point bitmap and the corresponding layout JSON. The fixture still builds the real settings window, renders all states and checks native controls. Direct `swift test` without that profile can produce different bounds on a Retina display.

The native keyboard, display clock and transition checks retain their normal graphical session. Both UI processes contribute JUnit reports and coverage. A missing sandbox tool, failed capture or missing comparison fails the run. If a future macOS release removes sandbox-exec, review a replacement fixture before migrating. Never substitute a different baseline or silently skip a state.

## Isolated tasks and review reports

Fetch the task base explicitly. The local helper defaults to `origin/main` and uses a local `work/scroll-fix` branch. With `--base` it uses the supplied revision without fetching. Map that branch to a shared prefix when pushing.

```sh
git fetch origin develop &&
python3 scripts/dev.py start scroll-fix --base origin/develop
# In the printed directory, fill out the generated plan and obtain approval.
# Implement the reviewed change and commit only the intended public inputs.
python3 scripts/dev.py verify
python3 scripts/dev.py report
```

The task plan stays local. Only the untracked plan identified in the worktree metadata and ordinary ignored outputs may remain outside the commit. Approval is a separate human decision. The command never stages, pushes, installs, creates a PR or cleans up a worktree. A failed setup leaves any partial checkout intact. Inspect `git worktree list` and the named branch before recovery.

Verification runs the full local CI suite even for documentation. It replaces generated CI evidence and the build ZIP. The reports in `artifacts/review/report.md` and `report.json` contain aggregate results. Copy the relevant figures into the PR template after review. The local manifest in the worktree Git directory binds evidence digests to the commit and run ID. Rebuilding the report does not run CI. Treat a nonzero exit, missing inputs, changed evidence or a different HEAD as requiring investigation and fresh verification. Only one dev.py verification or report operation may run per worktree. Do not run standalone build scripts in parallel in that checkout.

## Hosted macOS capacity

Once installed on the default branch, [the retry workflow](../.github/workflows/retry-macos.yml) uses a standard Ubuntu runner to inspect completed **Build and test** failures. It runs trusted default-branch code only. It never checks out PR code or downloads artifacts. The required check still runs on `macos-26`.

A failed run qualifies only when GitHub reports that the hosted runner was never acquired, the sole job has no assigned runner or steps, and the run still matches the current in-repository PR. The controller rechecks after 2 minutes for attempt two and after 5 minutes for attempt three. Manual reruns count toward that limit. The first controller watches for up to 20 minutes for the second result. Duplicate events serialize by run ID.

A queued job, user cancellation, test or build failure, changed revision, fork or missing evidence cannot trigger recovery. Keep the PR in draft until the original required check passes and fresh reviews finish. After three attempts report the run link and failure. Never lower thresholds or substitute the controller result for macOS CI.

## Cloud commands

Select the SmoothWheel environment. In the project root, use Git, Python 3.9+ and authenticated GitHub CLI with repository, Actions and artifact access. Use the environment's existing authentication. Never store tokens in this repository. When starting on main, first fetch and switch to the reviewed develop checkout in a clean task. Stop on missing access or divergent work.

```sh
git fetch --no-tags origin refs/heads/develop:refs/remotes/origin/develop
git switch --detach origin/develop
python3 scripts/cloud.py preflight
python3 scripts/cloud.py start fix/example
```

Start runs in this checkout and creates a private plan inside Git metadata. Follow [the review procedure](IMPLEMENTATION.md#codex-cloud). For an existing task switch to its own remote branch and resume the same PR. Do not rerun start on a branch with commits. Use feature/, fix/, performance/ or ci/. Keep the local worktree helper separate.

After approval, implementation and commit, run the portable tests, request both reviews and prepare a public summary using the [matching PR template](IMPLEMENTATION.md#pull-request-metadata) in ignored artifacts. Use the owner account for owner tasks. The draft command updates the supplied title and body even on reuse, adds the label and assignee, and verifies the saved result. Preserve existing reviewer evidence in the supplied file. The draft command repeats portable tests, checks generated tokens and links, and pushes only the task branch. It returns an existing Ready PR to draft even when the head SHA is unchanged. A matching head skips the push. Check for a matching PR before retrying an interrupted submission.

```sh
python3 scripts/tests/test_automation.py
python3 scripts/cloud.py draft --title "Describe the reviewed change" --body-file artifacts/body.md
gh pr checks "$PR" --watch
python3 scripts/cloud.py check "$PR"
```

Use the returned PR number for PR. Inspect the workflow with gh run view on failure. For a confirmed runner allocation failure, follow [Hosted macOS capacity](#hosted-macos-capacity). Never compete with an active controller or exceed three total attempts, including manual runs. For other confirmed infrastructure failures use gh run rerun once on the same run ID. The macOS workflow downloads both artifacts into fresh runner storage and validates their contents, including XML, image differences, coverage, timings and the app digest. The check command requires the successful verification step for the exact merge SHA, run attempt and both live artifact IDs. Read the aggregate metrics in the Actions summary. On machines with download access, add `--download-again` for a second independent check of both archives. Hosted macOS remains mandatory, including snapshots and release-mode budgets. A local Linux run covers portable tooling only.

Create a private artifacts/reviews.json object keyed by QA and Reviewer. Each value contains agent (distinct identifier), head and base (full reviewed SHAs), verdict and evidence (a concise finding). These are agent-reported records, not server authentication. Run the following only after updating the PR description and confirming the current checks. Readiness does not authorize merging.

```sh
python3 scripts/cloud.py ready "$PR" --reviews artifacts/reviews.json
```

If a task is interrupted, recheck the PR number, branch and base. Reacquire any missing reviews. Never rely on a cached report from an earlier attempt.
