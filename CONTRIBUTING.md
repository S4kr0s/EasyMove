# Contributing

Thanks for helping with EasyMove. Bug reports, ideas and pull requests are welcome.

- **Bugs and ideas:** open an issue with the template. For bugs, give your macOS version, EasyMove version (Finder → Applications → EasyMove → Get Info) and Mac model, and your display setup.
- **Pull requests:** keep them small and focused, and describe what you tested. Run `swift build`, `swift test` and `Tests/BuildScriptTests.sh` first; they must pass with no new warnings.
- **Text in the UI:** every new string goes into `Resources/en.lproj` and `Resources/de.lproj`. If you don't speak German, add the English text in both and say so in the PR.
- **Accessibility:** a local build signed ad hoc needs a new Accessibility grant after every build. Sign with your own Apple Development identity to keep it (`./build.sh` does this when it finds one).

By contributing you agree that your work is licensed under the GPL-3.0, like the rest of EasyMove.
