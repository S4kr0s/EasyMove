![EasyMove](docs/images/banner.jpg)

# EasyMove

Middle-click a Dock icon and that app's windows jump to the screen you're looking at.

If you use more than one display, you know the routine: you click an app in the Dock, nothing shows up
in front of you, and the window is sitting on your other monitor. With EasyMove you middle-click (or
⌃⌥-click) the app's Dock icon instead, and all of its windows move to the display under your pointer
and come to the front.

![Two displays: Calculator sits on the left screen while its Dock icon is middle-clicked on the right screen](docs/images/1-dock-click.jpg)

## Features

- **Middle-click or ⌃⌥-click** (Control+Option) a running app's Dock icon to bring all of its windows
  to the screen under the pointer and activate the app.
- **Keeps your layout**: each window keeps its relative position (top-left stays top-left) and shrinks
  to fit if the target display is smaller.
- **Rescues lost windows**: windows stranded off-screen, for example after unplugging a monitor, are
  centered on the target display.
- **Handles window states**: minimized windows are restored, full-screen windows are left alone.
- **Stays out of the way**: clicks on apps that aren't running, folders, stacks and the Trash go to the
  Dock as usual.
- **Menu bar only**: no Dock icon of its own. The menu shows whether EasyMove is ready, and the icon
  turns into a warning triangle when the Accessibility permission is missing.

![Calculator moved to the right display after middle-clicking its Dock icon there](docs/images/2-moved.jpg)
*After the click, the windows are on the display you clicked on.*

![EasyMove's menu bar menu: status line, About, Check for Updates, Copy Diagnostics, Settings and Quit](docs/images/3-menu-bar.jpg)
*The menu bar menu shows whether EasyMove is ready to move windows.*

![EasyMove Settings with Launch at login and the Updates section](docs/images/4-settings.jpg)
*Settings: Launch at login and updates.*

## Download & install

1. Download `EasyMove-<version>.zip` from the [latest release](https://github.com/S4kr0s/EasyMove/releases/latest).
2. Unzip it, move **EasyMove.app** to `/Applications` and open it. It is signed with an Apple Developer
   ID and notarized, so macOS opens it without warnings.
3. **First launch:**
   - macOS asks for **Accessibility** access. Turn EasyMove on in **System Settings → Privacy &
     Security → Accessibility**. macOS needs this permission before an app can see clicks on the Dock
     and move other apps' windows. EasyMove notices the change within a second, no relaunch needed.
   - EasyMove asks once whether it should open at login. You can change that later in Settings.

### Requirements

- macOS 15 Sequoia or later, Apple Silicon
- English and German

### Updates

EasyMove updates itself with [Sparkle](https://sparkle-project.org). On the second launch it asks once
whether to check for updates automatically (once a day). **Check for Updates…** is in the menu bar
menu and in **Settings…**, where you can also turn automatic checks off.

## Privacy

EasyMove has no accounts, analytics or telemetry. It reads the Dock and your windows locally, through
the macOS Accessibility API.

It contacts only these servers:

| Server | When | Why |
| --- | --- | --- |
| `github.com` | Update check (can be turned off) | Reads `appcast.xml` from the latest release |
| `release-assets.githubusercontent.com` | When you install an update | Downloads the update |

Update checks send no system profile or identifier. Builds from source have no update feed and make
no network connections.

## FAQ

### Why middle-click or ⌃⌥-click instead of the Dock's right-click menu?

macOS doesn't let other apps add items to the Dock's right-click menu, so EasyMove uses a click
gesture on the Dock icon instead. If you build from source, you can change the modifier keys in
`modifierGesture` in `Sources/EasyMove/DockClickWatcher.swift`.

### Why didn't windows on another Space move?

The macOS Accessibility API only shows windows on the current Space, so windows on other Spaces stay
where they are. Full-screen windows are left alone too.

### EasyMove still says it needs Accessibility, but the switch is on.

This happens when the app was replaced by a build with a different signature. In **System Settings →
Privacy & Security → Accessibility**, select EasyMove, remove it with **−** and add it again.
**Open Accessibility Settings…** in EasyMove's menu takes you there.

### I used an older build (AppMover or `com.s4kr0s.EasyMove`).

Your settings carry over, but you need to grant Accessibility to EasyMove again and turn *Launch at
login* back on in Settings. EasyMove tells you once if an older copy is still installed, so a Dock
click isn't handled twice.

## Build from source

You need Xcode 26 or later (Swift 6).

```sh
swift build                    # development build
swift test                     # unit tests
./build.sh                     # builds build/EasyMove.app
./build.sh --install           # installs and opens /Applications/EasyMove.app
./build.sh --release           # Developer ID build: hardened runtime, notarization, zip
Tests/BuildScriptTests.sh      # build script tests
Tests/ReleaseScriptTests.sh    # release script tests
```

`./build.sh` signs with your Apple Development identity when there is one, so the Accessibility grant
survives rebuilds (with ad-hoc signing you grant it again after every build). The comment at the top
of `build.sh` lists the environment variables for release builds. Development builds have no update
feed unless `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_KEY` are set.

## Contributing

Bug reports, ideas and pull requests are welcome. Open an
[issue](https://github.com/S4kr0s/EasyMove/issues) or read [CONTRIBUTING.md](CONTRIBUTING.md) first.
For security issues see [SECURITY.md](SECURITY.md).
Tried it with an unusual display setup or a Dock app it doesn't handle well? An issue about it helps a lot.

## Credits & license

Made by **Sakros** ([sakros.de](https://sakros.de)).
Built with [EasyKit](https://github.com/S4kr0s/EasyKit) and [Sparkle](https://sparkle-project.org); see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

<!-- Support: add GitHub Sponsors and Ko-fi links here once they exist. -->

Licensed under the [GNU General Public License v3.0](LICENSE).

---

Part of the **Easy apps** by Sakros:
[EasyMove](https://github.com/S4kr0s/EasyMove) · [EasyVolume](https://github.com/S4kr0s/EasyVolume) · [EasyDisplaySwitcher](https://github.com/S4kr0s/EasyDisplaySwitcher) · [EasyVirtualAudio](https://github.com/S4kr0s/EasyVirtualAudio) · [EasyMacDSP](https://github.com/S4kr0s/EasyMacDSP) · [EasyUnquarantine](https://github.com/S4kr0s/EasyUnquarantine) · [EasyLauncher](https://github.com/S4kr0s/EasyLauncher) · [EasyKit](https://github.com/S4kr0s/EasyKit)
