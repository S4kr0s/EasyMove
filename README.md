# EasyMove

Brings an app's windows to the display your mouse is on, straight from the Dock.

**Middle-click** or **⌃⌥-click** (Control+Option) an app icon in the Dock → all of that app's windows move to the screen under the pointer and the app comes to the front.

- Windows keep their relative position (top-left stays top-left), shrunk if they don't fit.
- Windows stranded off-screen (e.g. from a disconnected display) are centered on the target screen.
- Minimized windows are restored; full-screen windows are left alone.
- Clicks on non-running apps, folders, stacks and the Trash pass through to the Dock as usual.

## Requirements

macOS 15 Sequoia or later on a Mac with Apple Silicon. English and German.

## Build & install

Building needs a Swift 6 toolchain (Xcode 16 or later).

```sh
swift build           # development build
swift test            # unit tests
./build.sh            # builds build/EasyMove.app
./build.sh --install  # installs and launches /Applications/EasyMove.app
```

On first launch, grant **System Settings → Privacy & Security → Accessibility** to EasyMove. It starts working within a second, no relaunch needed. *Launch at login* is in EasyMove's Settings (menu-bar icon → Settings…).

## Notes

- The Dock's right-click menu can't be extended by third-party apps, so this is a click gesture on the icon instead. To change it, edit `modifierGesture` in `Sources/EasyMove/DockClickWatcher.swift`.
- When upgrading from a build with an older bundle identifier (AppMover, `com.s4kr0s.EasyMove`), your settings carry over, but grant Accessibility access to EasyMove again and re-enable *Launch at login* if you used it. EasyMove tells you once if the older copy is still installed.
- `./build.sh` signs with your Apple Development identity when you have one, so the Accessibility grant survives rebuilds. With ad-hoc signing you'd have to re-grant after every build. `./build.sh --release` builds the Developer ID release; see the comment at the top of `build.sh`.
- Only windows on the current Space are visible to the Accessibility API, so windows on other Spaces aren't moved.

## Privacy

EasyMove has no telemetry. It reads the Dock and your windows only through the Accessibility API, on your Mac.

Its only network connection is the update check (Sparkle). On its second launch EasyMove asks once whether to check automatically. Once a day, if *Automatically check for updates* is on, and whenever you choose *Check for Updates…*, it downloads `https://github.com/S4kr0s/EasyMove/releases/latest/download/appcast.xml`. GitHub redirects that request and update downloads to its release file host (`*.githubusercontent.com`). Its user agent names EasyMove and its version and Sparkle and its version. EasyMove sends no system profile and no identifier. The links in the About window (sakros.de, the GitHub repository) open in your browser only when you click them. Turn *Automatically check for updates* off in EasyMove's Settings to stop the daily check. The releases published here always check that GitHub feed. A copy you build yourself checks whatever feed its builder set: `./build.sh --release` takes another feed from `SPARKLE_FEED_URL`, and a development build has no feed and makes no connection unless `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_KEY` are set for a local update test.

## License

EasyMove is free software under the [GNU General Public License v3.0](LICENSE).
