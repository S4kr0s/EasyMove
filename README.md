![EasyMove](docs/images/banner.jpg)

# EasyMove

Middle-click a Dock icon and that app's windows jump to the screen you're looking at.

If you use more than one display on a Mac, you know the routine: you click an app in the Dock, nothing shows up on the screen in front of you, and the window is sitting off on your other monitor. EasyMove fixes that. Middle-click (or ⌃⌥-click) any running app's Dock icon, and all of its windows move straight to the display under your pointer and come to the front.

![Calculator moved from the left display to the right display after middle-clicking its Dock icon](docs/images/2-moved.jpg)

## What it does

- **Middle-click or ⌃⌥-click** (Control+Option) a running app's Dock icon to bring all of its windows to the screen under your mouse and activate the app.
- **Keeps window layout**: each window keeps its relative position (top-left stays top-left) and shrinks to fit if the target display is smaller.
- **Rescues off-screen windows**: windows stranded off-screen—like after unplugging a monitor—are centered on the target display.
- **Handles window states sensibly**: minimized windows are restored; full-screen windows are left alone.
- **Stays out of the way**: clicks on non-running apps, folders, stacks, and the Trash pass straight through to the Dock as usual.
- **Menu bar only**: no Dock icon of its own, with *Launch at login* in Settings (menu bar icon → Settings…).

![Two displays: Calculator sits on the left screen while middle-clicking its Dock icon on the right screen](docs/images/1-dock-click.jpg)
*Middle-click or ⌃⌥-click a Dock icon on the display where you want the app's windows.*

![EasyMove menu bar menu showing status and controls](docs/images/3-menu-bar.jpg)
*EasyMove lives quietly in your menu bar and shows whether it is ready to move windows.*

## Download & install

1. Download `EasyMove-1.0.0.zip` from the [latest GitHub Release](https://github.com/S4kr0s/EasyMove/releases/latest).
2. Unzip it, drag **EasyMove.app** into `/Applications`, and open it. EasyMove is signed with an Apple Developer ID and notarized, so it opens without Gatekeeper warnings.
3. On first launch, macOS asks for **Accessibility** access. Enable EasyMove in **System Settings → Privacy & Security → Accessibility**.
   - Why? macOS requires Accessibility permission to see clicks on the Dock and to move other apps' windows.
   - EasyMove detects the permission automatically and starts working within a second—no relaunch needed.
4. Optional: click the EasyMove icon in the menu bar, open **Settings…**, and turn on **Launch at login**.

## Requirements

- macOS 15 Sequoia or later
- Apple Silicon Mac
- Available in English and German

## Updates

Updates are built in using [Sparkle](https://sparkle-project.org). On your second launch, EasyMove asks once whether to check GitHub Releases automatically once a day. You can also check manually anytime via **Check for Updates…** in the menu bar, or turn automatic checks off in **Settings…**.

## FAQ & troubleshooting

### Why middle-click or ⌃⌥-click instead of the Dock's right-click menu?

macOS doesn't allow third-party apps to add items to the Dock's right-click menu, so EasyMove uses a click gesture on the Dock icon instead. If you build from source, you can change the keyboard modifier via `modifierGesture` in `Sources/EasyMove/DockClickWatcher.swift`.

### Why didn't windows on another Space move?

macOS's Accessibility API only exposes windows on the current Space, so windows on other Spaces aren't moved. Full-screen windows are also left untouched.

### EasyMove still says Accessibility permission is needed, even though the toggle is on.

This can happen if you replaced the app with a different build or signature. Open **System Settings → Privacy & Security → Accessibility**, select EasyMove, remove it with the `−` button, and add it again. You can also jump there directly via **Open Accessibility Settings…** in EasyMove's menu bar menu.

### Upgrading from an older build (AppMover or `com.s4kr0s.EasyMove`)?

Your settings carry over, but you'll need to grant Accessibility access to EasyMove again and re-enable *Launch at login* in Settings. EasyMove warns you once if an older copy is still installed so a Dock click isn't handled twice.

## Building from source

Building requires a Swift 6 toolchain (Xcode 26 or later).

```sh
swift build           # development build
swift test            # unit tests
./build.sh            # builds build/EasyMove.app
./build.sh --install  # installs and launches /Applications/EasyMove.app
```

`./build.sh` signs with your Apple Development identity when available so the Accessibility grant survives rebuilds (with ad-hoc signing you have to re-grant it after each build). `./build.sh --release` builds a Developer ID release; see the comment at the top of `build.sh` for its environment variables. Development builds have no update feed unless `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_KEY` are set.

## Privacy

EasyMove has no telemetry, no accounts, and no analytics. It reads the Dock and your windows only locally through the macOS Accessibility API.

Its only network connection is the optional Sparkle update check, which fetches `appcast.xml` from GitHub Releases (and update archives from `*.githubusercontent.com`). It sends no system profile or identifier, and you can turn automatic checks off in Settings. Development builds have no update feed and make no network connections at all.

## Credits, support & license

Made by **Sakros** ([sakros.de](https://sakros.de)).

Built with [EasyKit](https://github.com/S4kr0s/EasyKit) and [Sparkle](https://sparkle-project.org) — see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

<!-- Support: add GitHub Sponsors and Ko-fi links here once they exist. -->

Licensed under the [GNU General Public License v3.0](LICENSE).

---

Part of the **Easy apps** by Sakros:
[EasyMove](https://github.com/S4kr0s/EasyMove) · [EasyVolume](https://github.com/S4kr0s/EasyVolume) · [EasyDisplaySwitcher](https://github.com/S4kr0s/EasyDisplaySwitcher) · [EasyVirtualAudio](https://github.com/S4kr0s/EasyVirtualAudio) · [EasyMacDSP](https://github.com/S4kr0s/EasyMacDSP) · [EasyUnquarantine](https://github.com/S4kr0s/EasyUnquarantine) · [EasyLauncher](https://github.com/S4kr0s/EasyLauncher) · [EasyKit](https://github.com/S4kr0s/EasyKit)
