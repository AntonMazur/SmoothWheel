<p align="center">
  <a href="https://smoothwheel.app">
    <img src="docs/assets/app-icon.png" alt="SmoothWheel app icon" width="128" height="128" />
  </a>
</p>

<h1 align="center">SmoothWheel</h1>

<p align="center"><strong>A familiar mouse. A smoother Mac.</strong></p>

<p align="center">
  Turn stepped mouse-wheel scrolling into a smoother, more comfortable experience.<br />
  A native macOS menu-bar app, built with Swift and AppKit.
</p>

<p align="center">
  <a href="https://github.com/AntonMazur/SmoothWheel/releases/latest"><img src="https://img.shields.io/github/v/release/AntonMazur/SmoothWheel?style=flat-square&amp;color=FF6857" alt="Latest release" /></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-333333?style=flat-square&amp;logo=apple&amp;logoColor=white" alt="macOS 13 or later" />
  <img src="https://img.shields.io/badge/Download-Apple%20Silicon-333333?style=flat-square" alt="Apple Silicon download" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-333333?style=flat-square" alt="MIT license" /></a>
</p>

<p align="center">
  <a href="https://github.com/AntonMazur/SmoothWheel/releases/latest/download/SmoothWheel.zip"><img src="https://img.shields.io/badge/Download%20for%20Mac-FF6857?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="Download SmoothWheel for Mac — Apple Silicon" /></a>
</p>

<p align="center">
  <a href="https://smoothwheel.app">Website</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="CHANGELOG.md">Release notes</a> ·
  <a href="https://github.com/AntonMazur/SmoothWheel/issues">Report an issue</a>
</p>

<p align="center">Free and open source. No account. No analytics in the app.</p>

> The download is **ad-hoc signed and not notarized**. macOS may require explicit approval before opening it. Accessibility permission is required. [Compatibility details](#compatibility-and-known-limitations).

[New in 0.5.1](CHANGELOG.md#051--2026-12-26) · Slow wheel steps feel more even. The three built-in presets scroll farther with the same smoothing. Select a preset again to use its new speed. [Version history](https://smoothwheel.app/whats-new/)

## Make scrolling feel right

Choose a preset, save your own scrolling settings, and keep the original behavior in apps you exclude.

<table>
  <tr>
    <th align="center">Find your feel</th>
    <th align="center">Switch saved presets</th>
    <th align="center">Choose where it works</th>
  </tr>
  <tr>
    <td align="center"><img src="Tests/SmoothWheelAppCoreTests/Snapshots/settings-active-light.png" alt="SmoothWheel scrolling settings with a preset picker, speed and smoothing controls, and reverse direction" width="280" /></td>
    <td align="center"><img src="Tests/SmoothWheelAppCoreTests/Snapshots/presets-selected-light.png" alt="Presets picker with built-in options and the saved presets Reading and Work" width="280" /></td>
    <td align="center"><img src="Tests/SmoothWheelAppCoreTests/Snapshots/settings-exclusions-populated-light.png" alt="SmoothWheel app exclusions screen for choosing applications that keep their original scrolling" width="280" /></td>
  </tr>
  <tr>
    <td align="center">Adjust speed, smoothing, and direction.</td>
    <td align="center">Save and switch between named settings.</td>
    <td align="center">Per-app exclusions.<br />Your preferences, your workflow.</td>
  </tr>
</table>

[See all screens in light and dark appearance](docs/screenshots/README.md).

## Why SmoothWheel?

- **Smoother wheel scrolling.** Smooth discrete vertical and horizontal input from standard third-party mouse wheels.
- **Your preferred feel.** Start with one of three built-in presets, or save your own speed, smoothing, and wheel direction under a name.
- **Trackpad-friendly.** Continuous trackpad events pass through unchanged.
- **Control when you need it.** Per-app exclusions, Option to bypass, and Control/Command scrolling-shortcut passthrough.
- **Try it as you tune it.** A built-in scroll playground lets you test your settings.
- **Private and native.** Preferences stay on your Mac. Only a confirmed manual update check contacts GitHub. SmoothWheel requires no account or third-party runtime dependencies.

## Get started

**Using Homebrew?** Install from the [developer-maintained tap](https://github.com/AntonMazur/homebrew-tap):

```sh
brew install --cask antonmazur/tap/smoothwheel
```

Then open SmoothWheel from Applications and follow steps 2–3 below. The current build requires Apple Silicon. See the [installation guide](docs/INSTALL.md) for first launch, updates, removal, and existing manual installations.

**Prefer a direct download?**

1. [Download SmoothWheel.zip](https://github.com/AntonMazur/SmoothWheel/releases/latest/download/SmoothWheel.zip), extract it, and move **SmoothWheel.app** to **Applications**.
2. Open the app and grant access in **System Settings → Privacy & Security → Accessibility**.
3. If you just granted access, turn on **Enable smoothing**. Start with **Balanced**. Adjust speed and smoothing to your preference, or try the built-in **Playground**.

Once setup is complete, SmoothWheel starts quietly in the menu bar with smoothing enabled. Choose **Launch at Login** in the mouse menu to start automatically when you sign in. **Pause Smoothing** lasts until you resume or relaunch. Hold **Option** while scrolling to temporarily bypass it. Add an app under **App exclusions** to keep its original scrolling. Close the settings window to keep SmoothWheel in the menu bar; quit from its menu.

### Menu bar controls

The mouse icon means smoothing is active. A pause circle means it is off. Choose **Presets** to apply a built-in or saved preset, even while paused. A checkmark identifies the current preset. Select a modified preset again to restore its saved settings.

Press **Control–Option–Command–S** to pause or resume from any app. Uncheck **Global Shortcut** to release those keys. If registration fails, resolve the shortcut conflict and choose **Retry Global Shortcut**.

After wake or a lost event tap, SmoothWheel tries to restore an active session up to three times. A manual pause lasts until you resume or relaunch. If Accessibility access was revoked, restore access and select **Enable Smoothing**.

Choose **Check for Updates…** to compare the installed version with the latest stable release and read the release notes. After confirmation, SmoothWheel requests public release information from GitHub, which receives standard network information such as your IP address. The app compares versions locally and sends no scrolling data or preferences.

### How it behaves

The 1× baseline travels three times the native wheel distance. Exclusions follow the event’s receiving process, including inactive windows and system popovers. Known destinations use a cached identity lookup; asynchronous Accessibility hit-testing is a fallback for events without recipient metadata. An unresolved wheel burst passes through natively until its next burst. Background document renderers are tracked too, so Notes attachments receive smoothing and direction settings. Continuous events from other utilities pass through unchanged.

The [0.3.17 release notes](CHANGELOG.md#0317--2026-11-19) explain the scrolling fixes and include measured callback timing, frame intervals and test coverage, with their limits.

## Help test your mouse

Using a Logitech, Razer, Microsoft, or another standard mouse? A five-minute test can help other Mac users choose with more confidence. Reports of smooth scrolling are just as useful as bug reports.

**[Share your mouse and app results](https://github.com/AntonMazur/SmoothWheel/issues/new?template=compatibility_report.yml)** · [Compatibility table and test guide](docs/COMPATIBILITY.md)

## Compatibility and known limitations

Version **0.5.1** targets Apple Silicon Macs running macOS 13 or later. The app is ad-hoc signed and is not notarized. Broader testing with physical mice, third-party apps and macOS 13 is still pending. Slight movement at the end of a scroll has been reported in Gmail. See the [changelog](CHANGELOG.md) for details of the reverted Chrome-specific trial.

## Saved presets

Open **Preset → Save** to name your current speed, smoothing, and direction. Select a saved name to restore it. Open **Manage presets**, choose a saved name, then use **Rename** or **Delete**. After adjusting a saved preset, the picker shows **Modified**. Use **Save** to keep those adjustments as a new preset. Reset Scrolling Settings keeps your saved library.

Presets stay on your Mac. Names are 1–40 characters and unique, with room for 50 saved presets. Exclusions and the Enable smoothing switch are separate settings.

[See the preset screens](docs/screenshots/README.md).

## Build and test

Requires macOS with Xcode 16+ and Swift Testing. The package targets macOS 13; the host architecture is built. macOS 14+ uses a display-linked clock, with a timer fallback on macOS 13.

```sh
./scripts/test.sh
./build.sh
./scripts/package-source.sh
```

See [testing and measurement](docs/TESTING.md) for coverage gates, snapshot review, and the optimized engine benchmark.

The built app ZIP is `releases/SmoothWheel.zip`. Follow [Get started](#get-started) to install it. Rebuilding changes the ad-hoc signature and may require refreshing its existing Accessibility approval.

## Structure

- `Sources/ScrollCore`: motion mathematics and shared presets.
- `Sources/ScrollEvents`: testable Quartz event conversion.
- `Sources/ScrollTiming`: target-display frame clock.
- `Sources/SmoothWheelAppCore`: native controls, settings, diagnostics, and testable engine coordinator.
- `Sources/SmoothWheel`: executable entry point.
- `Tests`: production-engine replays, UI snapshots, motion, native scrolling, resolver, and clock regressions.
- `design/tokens/soft-form.json`: native design-token source.
- `scripts`: build support, validation, and reproducible benchmarks.
- `docs`: release steps and performance investigations.

The website is a separate project. No website source, design boards, or website Git history is included here.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [release preparation](docs/RELEASE.md). Use focused pull requests and meaningful behavior tests. There are no third-party runtime dependencies.

## License

[MIT](LICENSE). Independent project; no affiliation with Apple, Razer, or other mouse manufacturers.
