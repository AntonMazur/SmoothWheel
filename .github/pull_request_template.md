<!-- Remove instructions before submitting. Use "N/A" with a reason for irrelevant fields.
     Keep private plans, raw logs, local paths and user data out of the PR. -->
## Change and scope

- Problem and user impact
- What changed and what stays the same
- Related issue and reviewed proposal revision, or reason this is a small correction

## Verification

<!-- Run python3 scripts/dev.py verify on the committed change. Copy reviewed figures
     from artifacts/review/report.md. Link the GitHub Actions run when available. -->
- Tested commit and CI run
- macOS, architecture, Xcode and workload
- Failed, skipped or pending checks and their impact

| Scenario | Before | Target and tolerance | Observed | Evidence |
| --- | --- | --- | --- | --- |
| Intended behavior | | | | |
| Failure or cancellation | | | | |

<!-- Keep applicable items. Use exact units and list remaining gaps. -->
- Regression tests and coverage by affected module
- UI changes, screenshots, semantic differences and worst pixel error
- Optimized callback p95, sample counts and frame intervals, reported separately
- Physical wheel or permission checks, hardware and observed behavior

## Independent agent reviews

<!-- Record reviewed summaries only. Use one row per agent and checkpoint.
     For promotion, link prior task reviews. Record fresh candidate reviews separately. -->
| Checkpoint | Agent | Revision / CI run | Verdict | Evidence, findings and resolution |
| --- | --- | --- | --- | --- |
| Before implementation | Architecture Reviewer | | Pending | |
| Before push | QA | | Pending | |
| Before push | Reviewer | | Pending | |
| After CI | QA | | Pending | |
| After CI | Reviewer | | Pending | |

- [ ] Task targets develop or promotion goes from develop to main.
- [ ] Branch is current, macos passed, both agents passed on current evidence and all review threads are resolved.

## Risk and recovery

- Compatibility, saved settings and privacy impact
- Rollback steps and any separate repository follow-ups

## Review checklist

- [ ] The diff matches the approved scope and contains no private evidence.
- [ ] The evidence covers the current commit and identifies missing checks.
- [ ] Thresholds and reviewed baselines are preserved or changes have separate approval.

User acceptance is pending unless explicitly recorded. Merging does not authorize a release.

## Independent reviews

| Role | Head and base SHA | Verdict | Evidence and resolution |
| --- | --- | --- | --- |
| QA | | Pending | |
| Reviewer | | Pending | |

Keep the PR in draft until both reviews and the current macOS run pass. Link the run and report the tested merge SHA. Never include private plans or credentials.
