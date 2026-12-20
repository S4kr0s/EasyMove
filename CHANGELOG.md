# Changelog

All notable changes to EasyMove are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [1.1.0] - 2026-12-17

### Changed
- Eliminated idle polling and global Dock AX IPC, fixed AXValue safety hazards, and streamlined the codebase.
- Updated `EasyKit` to 1.0.1 for lower idle CPU, smaller memory footprint, and deferred updater startup.

## [1.0.0] - 2026-11-30

First public release: free and open source under GPL-3.0.

### Added
- German interface, next to English.
- The menu explains what to do when Accessibility access is missing, opens the right settings page, and EasyMove starts working as soon as access is granted, without a relaunch. When access is revoked it stops watching the Dock and says so.
- Check for Updates… in the menu and a Settings window with Launch at login and Automatically check for updates (Sparkle). Updates are signed and checked with an EdDSA key.
- About EasyMove with the version, the license, the source code link and acknowledgements, and Copy Diagnostics for bug reports.
- A one-time notice when an older copy of EasyMove (AppMover) is still installed, so a Dock click isn't handled twice.
- Signed with a Developer ID and notarized by Apple.

### Changed
- New bundle identifier `de.sakros.EasyMove`. Settings from older versions are carried over. macOS treats it as a new app, so Accessibility access and Launch at login have to be turned on once more; EasyMove offers Launch at login on its first launch.
