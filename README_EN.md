<div align="center">
  <img src="docs/icon.png" width="76" alt="Hotkey Router icon">
  <h1>Hotkey Router</h1>
  <p><strong>Keep your muscle memory. Route conflicting Mac shortcuts by active app instead of remapping them.</strong></p>
  <p>
    <a href="https://hotkey.peakarea.online"><strong>Interactive Demo ↗</strong></a>
    &nbsp;·&nbsp;
    <a href="https://github.com/hereiswink/hotkey-router/releases"><strong>Download macOS Beta ↗</strong></a>
    &nbsp;·&nbsp;
    <a href="#build-from-source">Build from Source</a>
    &nbsp;·&nbsp;
    <a href="https://github.com/hereiswink/hotkey-router/issues">Report an Issue</a>
    &nbsp;·&nbsp;
    <a href="README.md">简体中文</a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square" alt="macOS 14+">
    <img src="https://img.shields.io/badge/Apple_Silicon-arm64-111111?style=flat-square" alt="Apple Silicon">
    <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square" alt="Swift 6">
    <img src="https://img.shields.io/badge/License-MIT-544FE0?style=flat-square" alt="MIT License">
    <img src="https://img.shields.io/badge/UI-Simplified_Chinese-555555?style=flat-square" alt="Chinese UI">
  </p>
</div>

<p align="center">
  <img src="docs/hero-banner.png" width="840" alt="Hotkey Router: route a single shortcut to the active app menu or a global action">
</p>

## Why Hotkey Router?

Once you install an IDE, screenshot tool, translator, and launcher on macOS, global shortcuts inevitably collide—like pressing <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd> in your editor to find an action, only to trigger a global screenshot overlay.

| Approach | Trade-off |
| --- | --- |
| Remap one of the shortcuts | Breaks years of muscle memory, and some system/app shortcuts cannot be changed |
| Disable the background utility | Forces manual menu bar clicks every time you need it |
| **Hotkey Router** | **Keep your shortcuts**: choose once on collision or remember per app—when you pick the foreground app, the global action never fires |

## How It Feels

Suppose both your editor and a screenshot tool bind <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd>. Once the conflict is confirmed, press the shortcut again and release the modifiers:

<p align="center">
  <img src="docs/shortcut-en.gif" width="840" alt="Chooser illustration: press a number to run once, or hold Command to remember for the current app">
  <br><sub>Illustration with translated labels · Press a number once, hold ⌘ to remember per app, or press Esc to cancel (no countdown).</sub>
</p>

- **Choose once**: press <kbd>1</kbd> or <kbd>2</kbd> to run an action just this time; you will still be asked next time.
- **Remember per app**: press <kbd>⌘</kbd> + <kbd>1</kbd> / <kbd>2</kbd> to run and save the preference for the active app only. Remembering *Find Action* in your editor leaves <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd> untouched in Finder or your browser.
- **Input source switching support**: handles shortcut conflicts involving switching between two macOS input sources.
- **Visibility into hidden bindings**:
  - **Shortcut Checkup (`快捷键体检`)**: lists matching settings separately. A match or a notification alone cannot confirm a conflict.
  - **Shortcut Lab (`快捷键实验室`)**: start a 30-second check, switch to any app, and press a chord to review the foreground command, delivery notifications and verified response.
  - **Subtle menu bar feedback**: the branching icon lights up blue (foreground) or purple (global); Option-click (`⌥` + click) to pause or resume anytime.

## How It Works & Safety Guarantees

Hotkey Router takes a **conservative, observe-first approach** so it never hijacks unrelated keystrokes:

1. **Read-only by default**: on first launch, nothing is intercepted. You can inspect conflicts and try the chooser preview without granting routing control.
2. **First press passes through**: when automatic routing is enabled, the first trigger of an unseen conflict passes through naturally. Hotkey Router only creates a rule after verifying a unique foreground menu command and a verifiable global recipient (or a two-input-source switch).
3. **Runtime verification & true blocking**: before dispatching, it re-checks code signature, process, window, and menu state. Picking the foreground command blocks the global shortcut cleanly so it never flashes or fires.
4. **Automatic fallback**: if event monitoring is interrupted 3 times within a minute, routing automatically falls back to read-only mode so your keyboard is never stuck.

## Privacy & Permissions

Hotkey Router requires two sensitive macOS permissions. The full source code is published under the **MIT License** so you can audit it directly or build it yourself:

| Permission | Used Strictly For | Explicitly Never Done |
| --- | --- | --- |
| **Accessibility** | Reading the active app's menu items and invoking your chosen command | Never reads document/window text or clipboard contents |
| **Input Monitoring** | Detecting physical shortcut key chords | Never logs regular typing or uploads any keystroke data |

- **No Screen Recording permission required.**
- **100% local processing**: rules and history stay on your Mac; diagnostic reports are sanitized in memory and never uploaded automatically.
- **Network access**: prebuilt beta releases bundle [Sparkle](https://sparkle-project.org/) solely to check for updates (can be disabled in Settings). Source builds omit the update feed.

## Installation

**26.2.15 · Build 132** adds a guide that follows System Settings and checks Accessibility and Input Monitoring as you go. Expand the help section to drag the app icon into the list. Checkup compares launcher settings locally when both Skydive and uTools are running. A conflict requires a keypress matching a unique foreground command and a verified external response or input source change.

**26.2.14 · Build 131** reduces false conflicts for shared macOS actions such as Force Quit and rechecks the clicked display after window activation.

**26.2.13 · Build 130** shows a Dock icon while the main window is open. Right-click to pause, resume or open settings. Closing the window keeps the menu bar service running. Diagnostic feedback opens a GitHub form. If you opt in to prefilling the summary, the link sends it to GitHub and may remain in browser history. Review before posting publicly. Keep the full JSON private.

> **Using 26.2.11 or 26.2.12?** Download 26.2.13 or later from [Releases](https://github.com/hereiswink/hotkey-router/releases), verify the DMG, quit the old app and replace it in Applications.

> **Requirements**: Apple Silicon Mac, macOS 14 or later. *(Note: The current app UI is in Simplified Chinese.)*

1. Download the latest `.dmg` from the [**Releases page**](https://github.com/hereiswink/hotkey-router/releases).
2. Drag **热键路由** into **Applications**, eject the disk image, and launch it from Applications.
3. The beta is locally signed and has not been notarized by Apple. If macOS blocks it, check the download source and checksum and review [Apple’s guidance](https://support.apple.com/102445).
4. Open the **permission guide (`权限引导`)** on the home screen. Check shortcut responses in read-only mode before enabling automatic routing in the sidebar.

<details>
<summary><strong>Verify the DMG SHA-256 checksum (optional)</strong></summary>

Each release includes a matching `.sha256` file:

```sh
shasum -a 256 -c HotkeyRouter-*.dmg.sha256
```

</details>

## Build from Source

Requires macOS 14+ and a Swift 6 toolchain with Swift Testing (SwiftPM downloads Sparkle 2.11.1 on the first build).

```sh
git clone https://github.com/hereiswink/hotkey-router.git
cd hotkey-router

# 1. Run unit tests
swift test

# 2. Build the permission-free preview app (sample data; press 1 / 2 to try the chooser)
sh Scripts/build-preview.sh
open .build/preview/热键路由.app

# 3. Build the full menu bar app (uses a separate dev bundle ID and config path)
sh Scripts/build-monitor.sh
```

> Local builds use ad hoc signing by default (set `ROUTER_SIGN_ID` to reuse a local signing identity across rebuilds). See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

### Architecture

| Module | Responsibility |
| --- | --- |
| [RouterCore](Sources/RouterCore) | Key models, rule matching, context state machine, and routing decisions (no AppKit/UI deps) |
| [RouterDiscovery](Sources/RouterDiscovery) | Key mapping, event pairing, conflict candidates, and ownership detection |
| [RouterMonitor](Sources/RouterMonitor) | Menu bar UI, active-app tracking, Accessibility menu scanning, interception, and dispatch |
| [RouterStorage](Sources/RouterStorage) | Versioned JSON persistence, validation, and atomic writes |
| [RouterDesign](Sources/RouterDesign) | Design tokens, keycap views, and shared UI components |
| [RouterApp](Sources/RouterApp) | SwiftUI management window and permission-free preview app |

## FAQ

<details>
<summary><strong>Why doesn't the chooser appear for every shortcut?</strong></summary>

To avoid false interceptions, Hotkey Router requires a unique readable menu command in the foreground app and a verifiable global shortcut recipient (or a two-input-source switch). Internal editor-only bindings that are not exposed in the app's menu bar, or non-standard global hotkeys, are passed through untouched.

You can test any chord in **Shortcut Lab (`快捷键实验室`)**: start a check, switch to the target app, and press the shortcut within 30 seconds to inspect what macOS reports (use a harmless shortcut, as the original action may still run).

</details>

<details>
<summary><strong>How do I reset a remembered choice or pause routing?</strong></summary>

- **Cancel once**: press <kbd>Esc</kbd> while the chooser is open.
- **Reset to Ask Every Time**: find the conflict on the home screen and switch its policy back to `每次询问`.
- **Pause / resume instantly**: Option-click (`⌥` + click) the menu bar icon; right-click it to open the panel or quit.

</details>

<details>
<summary><strong>Where can I download the beta and check for updates?</strong></summary>

Open [Releases](https://github.com/hereiswink/hotkey-router/releases) and download the DMG and matching SHA-256 file under Assets. Releases from 26.2.13 use this repository’s [signed appcast](appcast.xml).

</details>

---

[Contributing](CONTRIBUTING.md) · [MIT License](LICENSE) · [Third-Party Notices](THIRD_PARTY_NOTICES.md)
