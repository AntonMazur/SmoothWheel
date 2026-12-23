# Scroll pacing

## Scope and approval

The user requested a PR for the reviewed scroll changes (“Подготовь пр на эти изменения”, 2026-12-23). The review identified a discontinuity above 3 points, late isolated packets, wasted wakeups and discarded elapsed time after a stall. No settings, routing, permissions, UI or distribution changes. Acceptance and physical validation pending.

## Proposal and checks

| Scenario | 0.5.0 baseline | Goal | Evidence |
| --- | --- | --- | --- |
| 120 Hz, 3.3 points, smoothing 0.45 | first packet 41.7 ms | within one tick of 3 points (25 ms) | ScrollCoreTests |
| 120 Hz, 3.6 points, smoothing 0.8 | last packet 108.3 ms, 25 ms maximum gap | last by 120 ms, gaps ≤50 ms, four points | production landing replay at 60 and 120 Hz |
| Fractional brake | clock runs past final packet | stop on last packet, retain credit until brake expires | ScrollEventsTests |
| 50 ms stall | 16.67 ms lost | recover within eight 120 Hz ticks, step ≤33.34 ms | ScrollCoreTests |
| Ordinary 90-point impulse and reversal | existing replay | first output within two refresh periods, preserve replay bounds | ScrollLandingReplayTests |

ScrollCore will limit the time constant for small impulses and amortize bounded time debt without queuing frames. ScrollEvents will advance silent braking lazily before a refill. ScrollEngine retains main-loop ownership and reports time to first output through opt-in aggregate diagnostics. Reset on interruption, preserve bypass and signed distance. Revert the change to roll back.

## Verification

Baseline values use the original Swift implementation at regular frame intervals. Run focused tests and macOS CI (scripts/test.sh, scripts/measure-engine.sh, build.sh). Compare release builds without coverage on the same Mac, callback p95 ≤2 ms across 5,000 inputs per path and 1,250 frame emissions. Collect first output, active tick p95 (≤18/10 ms at 60/120 Hz), probe duration and external rendering separately with a physical wheel in Safari, Chrome, Finder, Telegram and VS Code. See [testing](../TESTING.md). macOS measurements pending.

## Results

Implemented in this branch. Measured on Linux x86_64 with Swift 6.2, compiling the original (903beca) and changed ScrollSmoother with swiftc -O. One deterministic isolated impulse per condition, first tick one refresh period after input. Times below are simulated packet times in milliseconds, rounded to 0.1 ms. The review overestimated the old 3.3 and 3.6 delays because the old code could switch to a linear ramp before its first packet.

| Points / smoothing / Hz | Before | After |
| --- | --- | --- |
| 3 / 0.45 / 120 | 25, 41.7, 66.7 | 25, 41.7, 66.7 |
| 3.3 / 0.45 / 120 | 41.7, 58.3, 83.3 | 16.7, 33.3, 66.7 |
| 3.6 / 0.8 / 120 | 50, 75, 91.7, 108.3 | 16.7, 33.3, 58.3, 83.3 |
| 4.5 / 0.8 / 120 | 50, 108.3, 175, 300, 483.3 | 16.7, 25, 41.7, 66.7, 100 |
| 4.5 / 0.8 / 60 | 50, 116.7, 183.3, 300, 483.3 | 16.7, 33.3, 50, 66.7, 100 |

All 17 [ScrollCore tests](../../Tests/ScrollCoreTests/ScrollSmootherTests.swift) passed in an isolated release package. After a 50 ms stall and eight 120 Hz ticks, remaining distance matched regular integration within 0.000001 point. Sleeping and running brakes emitted identical refill sequences for ±3.6 and ±90.4 points after one and 120 idle ticks. The [production replay](../../Tests/SmoothWheelAppCoreTests/ScrollLandingReplayTests.swift), macOS integration, coverage and hardware measurements remain pending. No release requested.
