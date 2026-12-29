<p align="center">
  <a href="https://smoothwheel.app">
    <img src="docs/assets/app-icon.png" alt="SmoothWheel app icon" width="128" height="128" />
  </a>
</p>

<h1 align="center">SmoothWheel</h1>

<p align="center"><strong>Make any mouse feel native on Mac.</strong></p>

<p align="center">
  Enjoy smooth, natural scrolling with your favorite mouse.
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

<p align="center">
  <img src="docs/assets/wheel-comparison.png" width="900" alt="Illustration of six wheel steps down and back. The default list jumps one row at a time. SmoothWheel glides between rows and stops at the same place." />
</p>

> **Before you install** · The download runs on Apple Silicon Macs with macOS 13 or later. It’s ad-hoc signed and **not notarized**, so macOS may block the first launch. SmoothWheel needs Accessibility permission to handle wheel events. [First launch guide](docs/INSTALL.md#first-launch)

## Get started

[Download SmoothWheel.zip](https://github.com/AntonMazur/SmoothWheel/releases/latest/download/SmoothWheel.zip), unzip it and drag **SmoothWheel.app** into **Applications**. Or install with [Homebrew](https://github.com/AntonMazur/homebrew-tap) using the developer’s tap.

```sh
brew install --cask antonmazur/tap/smoothwheel
```

1. Open **SmoothWheel** from Applications. Grant access in **System Settings → Privacy & Security → Accessibility**.
2. Turn on **Enable smoothing** if you just granted access. Select **Balanced** and try the wheel in the **Playground**.
3. Hold **Option** as you scroll to compare with your usual wheel movement. Release it to feel the difference.

Close the settings window when you’re done. SmoothWheel stays in the menu bar. Click the mouse icon to reopen settings, turn on **Launch at Login**, or quit.

## Make the wheel feel right

In [0.5.1](CHANGELOG.md#051--2026-12-26), slow wheel steps feel more even. **Precise** now uses 1.0× speed, **Balanced** 1.3× and **Relaxed** 1.6×. Your saved settings stay the same. Select a built-in preset again to use its new speed.

If one click takes you too far, lower **Scroll speed**. If the page keeps moving too long after you stop, lower **Smoothing**. You can also reverse the wheel direction without changing your trackpad.

<table>
  <tr>
    <th align="center">Tune the wheel</th>
    <th align="center">Switch presets</th>
    <th align="center">Customize each app</th>
  </tr>
  <tr>
    <td align="center"><img src="Tests/SmoothWheelAppCoreTests/Snapshots/settings-active-light.png" alt="SmoothWheel scrolling settings with a preset picker, speed and smoothing controls, and reverse direction" width="280" /></td>
    <td align="center"><img src="Tests/SmoothWheelAppCoreTests/Snapshots/presets-selected-light.png" alt="Presets picker with built-in options and the saved presets Reading and Work" width="280" /></td>
    <td align="center"><img src="Tests/SmoothWheelAppCoreTests/Snapshots/settings-exclusions-populated-light.png" alt="Per-app scrolling with assigned presets and native scrolling" width="280" /></td>
  </tr>
  <tr>
    <td align="center">Adjust speed, smoothing, and direction.</td>
    <td align="center">Keep separate settings for reading and work.</td>
    <td align="center">Choose a preset or native scrolling for each app.</td>
  </tr>
</table>

[Browse all screens in light and dark mode](docs/screenshots/README.md)

### Save a setup for each task

Try a longer glide for reading and a quicker stop for spreadsheets. Choose **Preset → Save** to name each setup, then switch between them from **Presets** in the menu bar. Each preset remembers speed, smoothing and direction. Your per-app choices stay the same.

If you see **Modified**, select the preset again to restore it or choose **Save** to keep the changes under a new name. **Manage presets** lets you rename or delete saved presets. You can save up to 50 on your Mac, each with a unique name of 1–40 characters. Resetting scrolling settings keeps your library.

If your saved speed and smoothing exactly match a built-in preset from before 0.5.1, SmoothWheel keeps that setup as **Previous Balanced**, **Previous Precise** or **Previous Relaxed**. A one-time message in Settings tells you the name. Try the updated built-in and select the saved preset to switch back. An active named preset stays selected. If your library has no room for a new entry, your current values stay under **Custom**.

### Choose a preset for one app

Bring the app to the front, click the SmoothWheel menu bar icon and open the submenu named after the app. Choose a built-in or saved preset, **Native Scrolling** to bypass SmoothWheel, or **Use Global Settings** to remove the rule. The separate **Presets** menu still changes the global setting.

In **Settings → Per app**, use **Add an application…** to choose an app even when it’s closed. Change a row’s preset directly or choose **Remove** to return to your global settings. Existing exclusions appear as **Native scrolling**.

Built-in presets follow your global direction. Saved presets use their own direction and keep working when renamed. Deleting a preset returns its apps to global settings. Rules follow the app receiving the scroll, even in a background window. A document renderer with its own bundle ID can receive a different rule.

### Take a break from smoothing

• One scroll · Hold **Option** while scrolling.<br />
• One app · Choose **Native scrolling** under **Per app**.<br />
• All apps · Choose **Pause Smoothing** or press **Control–Option–Command–S**. Repeat to resume.

[Version history](https://smoothwheel.app/whats-new/) · [Installation, updates and removal](docs/INSTALL.md)

## Compatibility and known limitations

SmoothWheel works with the discrete steps of a mouse wheel, both vertically and horizontally. Trackpad gestures, continuous input from other utilities and scrolling shortcuts with Control or Command pass through unchanged. At **1×**, the wheel travels three times the native distance. The illustration above holds distance constant to show the difference in motion.

We’ve tested with a physical Razer mouse. Coverage across other mice, apps and macOS 13 is still limited. Some users may notice a small movement as scrolling stops in Gmail. See the [compatibility table](docs/COMPATIBILITY.md) and [changelog](CHANGELOG.md) for details.

**How does your mouse feel?** A quick report with your mouse model, macOS version and the app you tried helps other people check compatibility. [Share your results](https://github.com/AntonMazur/SmoothWheel/issues/new?template=compatibility_report.yml) even if everything worked.

### Troubleshooting

• **The shortcut is taken.** Uncheck **Global Shortcut** to free the keys, or resolve the conflict and choose **Retry Global Shortcut**.<br />
• **Smoothing stopped after sleep.** SmoothWheel tries up to three times to restore an active session after wake or loss of the event tap. If Accessibility access was revoked, restore it and turn on **Enable smoothing**. A pause circle in the menu bar means smoothing is off. A manual pause lasts until you resume or relaunch.

## Privacy and updates

Scrolling and preferences stay on your Mac. SmoothWheel has no analytics or third-party runtime dependencies.

Choose **Check for Updates…** and confirm to request release information from GitHub. GitHub receives standard network information, including your IP address. SmoothWheel compares versions locally and sends no scrolling data or preferences.

## Build and test

SmoothWheel is a native Swift and AppKit menu bar app. Build on macOS with Xcode 16 or later and Swift Testing. The scripts target the host architecture and produce `releases/SmoothWheel.zip`.

```sh
./scripts/test.sh
./build.sh
./scripts/package-source.sh
```

Follow [Get started](#get-started) to install a local build. Rebuilding changes its ad-hoc signature, so you may need to refresh Accessibility permission.

### How scrolling works

SmoothWheel smooths wheel events for the window receiving them. It caches the recipient and uses asynchronous Accessibility hit-testing when event metadata is missing. If it can’t determine the recipient, that burst keeps native scrolling. This also covers inactive windows, system popovers and background document renderers such as Notes attachments.

The app uses a display-linked clock on macOS 14 and later, with a timer fallback on macOS 13. See [testing and measurement](docs/TESTING.md) and the [0.3.17 timing results](CHANGELOG.md#0317--2026-11-19).

### Project map

• [ScrollCore](Sources/ScrollCore) handles motion and shared presets. [ScrollEvents](Sources/ScrollEvents) converts Quartz events. [ScrollTiming](Sources/ScrollTiming) drives the frame clock.<br />
• [SmoothWheelAppCore](Sources/SmoothWheelAppCore) contains settings, native controls, diagnostics and the engine coordinator. [SmoothWheel](Sources/SmoothWheel) launches the app.<br />
• The [test suite](Tests) covers engine replays, snapshots and regressions. [Design tokens](design/tokens/soft-form.json) define the visual system.<br />
• [Scripts](scripts) handle builds, verification and benchmarks. The [documentation](docs) covers release steps and performance investigations. The website lives in a separate repository.

## Contributing

See the [contribution guide](CONTRIBUTING.md) for focused pull requests and behavior tests. Maintainers can follow the [release guide](docs/RELEASE.md).

## License

[MIT](LICENSE). SmoothWheel is an independent project with no affiliation with Apple, Razer or other mouse manufacturers.
