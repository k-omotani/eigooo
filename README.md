# eigooo

A lightweight personal app for Japanese-to-English writing and English proofreading on iPhone and macOS.

Paste a few sentences, get copy-ready English first, and expand the details only when you want a Japanese explanation, alternatives, or proofreading changes. Inference runs entirely on-device with Apple Foundation Models; the app has no server communication, analytics, or input history.

## Features

- Automatic mode detection, plus manual Japanese → English and English proofreading modes
- Standard, polite, and casual tones for workplace chat
- Streaming result with one-tap copy
- Folded Japanese explanations, alternatives, and proofreading changes, generated only when expanded
- Clear, regenerate, paste, and keyboard shortcuts
  - `Cmd+Return`: convert
  - `Cmd+Shift+C`: copy result
  - `Cmd+Shift+R`: regenerate
  - `Cmd+Shift+Delete`: clear
- Japanese error and model-availability messages
- Light and dark mode, Dynamic Type, VoiceOver labels, and text selection

## Requirements

- Xcode 26 or later
- iOS 26 or macOS 26 or later
- A device that supports Apple Intelligence, with Apple Intelligence turned on
- The on-device model downloaded and ready
- A supported Apple Intelligence language configuration for Japanese and/or English

The deployment target is iOS 26 / macOS 26 because the first implementation uses Apple's Foundation Models framework.

## Build and run

1. Clone the repository.
2. Open `eigooo.xcodeproj` in Xcode.
3. Select the `eigooo` scheme.
4. In Signing & Capabilities, choose your personal team if Xcode asks. The project uses automatic signing and does not hard-code a team ID.
5. Choose **My Mac** or a connected iPhone as the run destination.
6. Press `Cmd+R`.

For an iPhone, the device may also need Developer Mode enabled and the developer certificate trusted in Settings.

### Run the macOS app built by CI (no Xcode needed)

Each CI run uploads an ad-hoc signed Release build of the macOS app as the `eigooo-macos.zip` artifact.

Download it from the latest successful run on `main`:

```sh
run_id=$(gh run list -R k-omotani/eigooo -w CI -b main -e push -s success -L 1 --json databaseId -q '.[0].databaseId // empty') &&
  [ -n "$run_id" ] &&
  gh run download "$run_id" -R k-omotani/eigooo -n eigooo-macos.zip &&
  open eigooo.app
```

`gh run download` extracts the zip, so `eigooo.app` appears in the current directory.

Pull request runs upload the same artifact. Only run artifacts from `main` or from pull requests you wrote yourself: the ad-hoc signature does not identify who built the app.

If you download `eigooo-macos.zip` from the Actions page in a browser instead, unzip it and remove the quarantine attribute before opening. The app is ad-hoc signed, not notarized, so Gatekeeper blocks a browser-downloaded copy:

```sh
ditto -x -k eigooo-macos.zip .
xattr -dr com.apple.quarantine eigooo.app
open eigooo.app
```

`project.yml` is included as an XcodeGen source of truth. If you use XcodeGen, regenerate the project with:

```sh
xcodegen generate
```

The generated `eigooo.xcodeproj` is also committed so XcodeGen is not required.

## Tests

Run the `eigoooTests` target from Xcode with `Cmd+U`. The tests cover language detection, input validation, prompt construction, details caching, and stale-result invalidation with a mock engine.

GitHub Actions also builds and tests the app without code signing on a macOS 26 runner, covering both macOS and iOS Simulator. CI verifies compilation and the mock-based unit tests; it does not exercise real Foundation Models inference, which requires Apple Intelligence hardware.

## Privacy

- No network requests
- No analytics
- No saved input or output history
- No account or API key
- Input is sent only to Apple's on-device Foundation Models framework

## Project structure

```text
eigooo/
  App/          App entry point
  Models/       Modes, tones, requests, validation, language detection
  Services/     WritingEngine protocol, prompts, Foundation Models engine
  ViewModels/   Streaming state, cancellation, details caching
  Views/        SwiftUI interface
  Resources/    Asset catalog
eigoooTests/    Unit tests
docs/DESIGN.md  Design memo
project.yml     XcodeGen project definition
```

## Status and limitations

The MVP implementation is complete in source form. Prompt quality and real-device behavior still need to be checked on Apple Intelligence hardware after building.

Current limitations:

- Shortcut, share-sheet, and App Intents integrations are not implemented yet.
- Input is limited to 1,200 characters to stay comfortably inside the on-device model's context window.
- The app icon asset catalog is a placeholder without final artwork.
- Model quality, latency, and guardrail behavior can vary by device and OS/model version.
- There is no fallback bundled model yet. The `WritingEngine` boundary is in place so another local runtime can be added later if Foundation Models quality is insufficient.

See [docs/DESIGN.md](docs/DESIGN.md) for the design background.
