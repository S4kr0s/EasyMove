# EasyMove

Menu-bar app, bundle identifier `de.sakros.EasyMove`, macOS 15+, Apple Silicon only. UI in English and German.

## Layout
- `Sources/EasyMoveCore`: logic without AppKit UI, unit-tested: `Placement` (window geometry), `Migration` (old bundle IDs `com.s4kr0s.EasyMove`, `dev.philipp.AppMover`), `PermissionMonitor` (Accessibility state, starts and stops the tap).
- `Sources/EasyMove`: the app (`main.swift` menu, `DockClickWatcher` event tap, `WindowMover` AX calls).
- `Resources/<lang>.lproj/Localizable.strings`: English text is the key. A new `String(localized:)` needs an entry in en and de, or `LocalizationTests` fails.

## Build and test
- `swift build`, `swift test` (unit tests), `Tests/BuildScriptTests.sh` and `Tests/ReleaseScriptTests.sh` (build and release scripts, with stubbed Apple tools).
- `./build.sh` builds `build/EasyMove.app` (Apple Development identity, else ad-hoc); `./build.sh --install` installs and launches `/Applications/EasyMove.app`.
- `./build.sh --release` is the Developer ID build; its header lists the environment it reads. Without notary credentials it signs and stops short of notarization, and `spctl` rejects the result; that's expected locally.
- Version: `VERSION` holds the marketing version; CFBundleVersion is the commit count (`git rev-list --count HEAD`), so CI checks out with `fetch-depth: 0`.
- Releases: push tag `v<VERSION>`; `.github/workflows/release.yml` builds in the protected `release` environment and publishes the zip and `appcast.xml`. Only Philipp pushes tags.
- Accessibility: a new signature or bundle ID needs a new grant. Granting is a click in System Settings; never script around TCC. Language checks: `build/EasyMove.app/Contents/MacOS/EasyMove -AppleLanguages "(de)"`.

<!-- etest:agents:begin -->
This repo's tests run on EasyTests, the home LAN's test runner (`etest`; `etest --help`). Suites (all Mac):
  - `easymove.package`: `swift test`, the XCTest unit tests (Placement, Migration, PermissionMonitor, LoginItem, Localization)
  - `easymove.bundle`: `Tests/BuildScriptTests.sh` (build.sh with stubbed Apple tools; needs `swift build` for Sparkle's tools)
  - `easymove.release`: `Tests/ReleaseScriptTests.sh` (release scripts with a stubbed gh)
  - `easymove.drag`: manual two-display drag and Accessibility revocation checklist
- `etest run <suite> --wait` from your checkout runs it on the right device against your working tree (uncommitted changes included) and prints the verdict. Prefer it to running the suite by hand.
- Exit codes: 0 pass · 1 test failure (yours to fix) · 2 infra (a device or tool problem, not your code: report it, don't change tests for it) · 3 still running after the wait (`etest wait <run>` picks it up again) · 4 over budget · 5 cancelled.
- After a failure: `etest log <run> [test]`, fix, then `etest rerun <run> --failed --wait`. `etest history <suite> [test]` shows whether a test is flaky or was already failing on main.
<!-- etest:agents:end -->

<!-- tix:agents:begin -->
tix holds this repo's tickets. Use it only when Philipp mentions tix or a ticket, or in a tix run (`TIX_RUN` or `TIX_BATCH` set, or a folder under `~/Projects/.tix-wt`); otherwise work on a branch with a PR to main. In a tix run, run `tix claim <id>`; it prints your steps. Coordinators: `tix procedure coordinator --project EMOV`.
<!-- tix:agents:end -->
