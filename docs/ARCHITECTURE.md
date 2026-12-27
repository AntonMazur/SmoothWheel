# Architecture and project structure

Use this map when planning a feature. `Package.swift` is the source of truth for target dependencies. Place behavior in its existing responsible module and keep dependency direction consistent; propose a structural change in the feature review when necessary.

## Production modules

| Path / target | Responsibility | Package dependencies |
| --- | --- | --- |
| `Sources/ScrollCore` | Motion mathematics and shared preset definitions | None |
| `Sources/ScrollEvents` | Quartz packet conversion, burst routing, recipient registry, asynchronous target resolution | `ScrollCore` |
| `Sources/ScrollTiming` | Display-linked frame scheduling and timer fallback | None |
| `Sources/SmoothWheelAppCore` | Production engine coordinator, settings/lifecycle integration, native UI, optional diagnostics | `ScrollCore`, `ScrollEvents`, `ScrollTiming` |
| `Sources/SmoothWheel` | Thin executable entry point | `SmoothWheelAppCore` |

The dependency graph has no edge from engine modules back to the UI/coordinator. Keep shared motion logic in ScrollCore rather than duplicating it in controls or tests. Put target identity and routing policy in ScrollEvents, and scheduling mechanics in ScrollTiming; the coordinator connects them to settings and native event delivery.

Preserve existing state ownership and lifecycle contracts when crossing module boundaries. Input/frame callbacks stay bounded; asynchronous resolution and diagnostic writing must not block them. The detailed invariants are in [AGENTS.md](../AGENTS.md).

### Source layout

Within ScrollEvents, `Recipients/` groups recipient lookup and the registry. Packet conversion and routing state stay at the target root. SmoothWheelAppCore groups related files inside one target.

| Directory | Responsibility |
| --- | --- |
| Application | App session, dependency wiring and recovery |
| Engine | Main-run-loop input and frame coordination |
| Diagnostics | Opt-in recording and aggregate output |
| Menu | Quick controls and shortcut registration |
| Presets | Configuration, validation and persistence |
| Settings | Window, motion and surfaces, with library and dialog controllers in Settings/Presets |
| Design | Shared controls and generated tokens |
| Updates | Version checking and release notes |

Tests follow the corresponding responsibilities. Keep `SnapshotSupport.swift` beside `Snapshots/` because it resolves fixtures relative to its own path. File-level coverage uses exact paths in `scripts/coverage_paths.py`.

### Session and settings

The delegate owns the session, recovery timer and Objective-C actions. `Application/SettingsCommands.swift` shares its engine and defaults. Commands apply scalar values, maintain exclusions and own the single preset store. A changed configuration cancels motion and writes settings before the delegate refreshes the interface. Reapplying identical values still cancels motion and synchronizes the controls without rewriting scalar preferences.

The window uses `SettingsCoordinating` and the library uses `PresetApplying`. A preset editor captures the opening configuration and validates against the current store at commit time. `SettingsPages` creates one set of controls per window. `SettingsLayout` shares layout helpers. `Settings/Exclusions/ExclusionList.swift` owns row identity, viewport anchoring and row transitions. The window keeps navigation, overlays and focus restoration.

### Per-app scrolling

The menu captures the frontmost bundle ID when it opens. The menu and the settings list share AppScrollMenu and one SettingsCommands operation. AppPresetAssignments stores versioned references to built-ins or saved UUIDs. Native scrolling uses the existing excluded IDs, which take precedence on conflicting data. Removing a rule clears both. Unreadable data remains untouched. A missing saved preset uses the global configuration until the reference resolves or the user replaces it.

SettingsCommands resolves references into a lookup on settings changes. ScrollEngine keeps global values separate from the effective stream values. Any active assignment or exclusion enables the existing asynchronous discovery path. ScrollRoutingState preserves native bursts when ownership is unknown. For smoothed events, the engine uses the receiving bundle ID to set the stream configuration before accepting the input. Frames continue with those values until cancellation or completion. Neither callback reads preferences or queries the preset library.

### Manual updates

`Updates/UpdateAction.swift` obtains consent before starting a single request and restores the menu item on completion. Termination cancels the task. `ReleaseClient.swift` owns the ephemeral session and HTTP checks. `ReleaseCheck.swift` parses stable numeric versions and constructs a fixed GitHub release URL. Tests substitute the fetch operation with local responses.

### Saved presets

`SavedScrollPreset.swift` defines the configuration value, stable identity, names, and validation. `SavedPresetStore.swift` owns one bounded, versioned UserDefaults collection and selection metadata. `PresetSelection` derives the current built-in choice and modified title for the menu, library and settings button. Saved rows in the library retain their plain names. The current scalar settings remain the source used at launch; saving or managing a preset does not enable smoothing or change exclusions.

At settings load, `PreviousPresetMigration` checks for an exact, persisted pre-0.5.1 pair with no active named preset. It records a local save intent before the store selects or creates the matching record. A pending notice survives background launches until the Scrolling page becomes visible and active. The completed marker prevents repeat migrations after edits or deletion. The store never replaces a user record on a name collision. The standard global configuration and per-app references remain intact.

`SettingsWindowController` owns presentation, background input isolation, and focus restoration. `PresetLibraryController` presents built-in and saved choices. `PresetManagerController` tracks a record selected for Rename or Delete independently of the active selection. `PresetNameController` handles naming and validation feedback. `PresetDeleteController` presents the named confirmation. Both dialog controllers use the Soft Form `DesignAlertPanel` through the existing settings overlay. Storage rules remain outside view construction and input processing.

`SettingsMotion` handles UI-only fades and row positioning within SmoothWheelAppCore. It animates the original AppKit backing layers and retains at most one departing presentation and one departing row. `SettingsSurface` isolates outgoing views from hit testing, key equivalents, and accessibility. The window controller transfers logical ownership and the first responder immediately. Transition cleanup belongs to the current exit for each slot, so an interrupted exit cannot remove a reactivated surface. Storage operations commit before UI feedback runs. The render-only switch transition samples its displayed knob position and follows the committed engine or settings state.

## Supporting structure

| Path | Purpose |
| --- | --- |
| `design/tokens/soft-form.json` | Shared Soft Form design-token source |
| `Sources/SmoothWheelAppCore/Design/DesignTokens.swift` | Generated native tokens; regenerate using `scripts/generate-design-tokens.py` |
| `Sources/SmoothWheelAppCore/Design/DesignSystem.swift` | Reusable native surfaces, buttons, sliders, and preset control |
| `Sources/SmoothWheelAppCore/Design/DesignSwitch.swift` | Native switch with its private transition |
| `Resources` | App bundle metadata and brand assets |
| `Tests/ScrollCoreTests`, `Tests/ScrollEventsTests`, `Tests/ScrollTimingTests` | Tests for their corresponding production modules |
| `Tests/SmoothWheelAppCoreTests` | Production-coordinator regressions, measurements, diagnostics, and UI snapshots |
| `Tests/SmoothWheelAppCoreTests/Snapshots` | Reviewed semantic/raster baselines and routing replay snapshot |
| `scripts` | Build support, token generation, validation, measurements, and source packaging |
| `docs/plans` | Feature proposals, review decisions, measurable criteria, and actual results |
| `artifacts` | Generated test, coverage, and performance evidence; ignored by Git |
| `.github/workflows/ci.yml` | Existing test, measurement, build, and evidence pipeline |

## Planning and review requirements

For each change, map files to responsibilities, identify consumers and dependency direction, and choose the matching test targets. Keep a new feature inside existing modules when their responsibilities fit. New targets, dependencies, languages, or shared components require a rationale in the reviewed proposal; implementation must not silently introduce a parallel architecture.

Follow [the implementation workflow](IMPLEMENTATION.md), [the design system](../design/README.md), and [testing and measurement](TESTING.md). Update this map when an approved structural change lands. The private website and public Homebrew tap are separate repositories; app code and public source archives must remain independent of private website files.

## Development automation

The local plan command and PR templates link review to evidence. The Cloud commands and the separate PR label workflow share classification in `scripts/pr_metadata.py`. That workflow runs only protected base code with read access to contents and write access to PRs. It treats file names as data and never checks out the proposed changes. The read-only build workflows in .github/workflows call scripts/ci.py, which invokes the existing test, measurement and build scripts and verifies their outputs. scripts/tests/test_automation.py exercises those contracts with temporary fixtures. The manual release-candidate workflow calls scripts/verify-release.py around the same checks. It consumes a single build and stages only verified payloads, apart from diagnostics. These tools depend on the existing Python standard library, Git and macOS toolchain. No Swift target depends on them.
