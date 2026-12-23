# eigooo

A lightweight personal app for Japanese-to-English writing and English proofreading on iPhone and macOS.

Paste a few sentences, get copy-ready English first, and expand the details only when you want corrections explained, other phrasings, or word meanings. Inference runs entirely on-device with Apple Foundation Models; the app has no server communication, analytics, or input history.

## Features

- Automatic mode detection, plus manual Japanese → English and English proofreading modes
- Standard, polite, and casual tones for workplace chat
- Streaming result with one-tap copy
- Cmd+J on macOS: select text in any app and press it to convert the selection
- The last 10 results, kept on the device and cleared with one action
- Japanese translation below every proofreading result
- Folded details, generated only when expanded
  - What proofreading changed, with a reason for each change in Japanese
  - Three other phrasings: casual, standard, and polite
  - Meaning and usage of the words and phrases, in Japanese (up to 18 words)
- Clear, regenerate, paste, and keyboard shortcuts
  - `Cmd+Return`: convert
  - `Cmd+Shift+C`: copy result
  - `Cmd+Shift+R`: regenerate
  - `Cmd+Shift+Delete`: clear
- Japanese error and model-availability messages
- Side-by-side layout in wide windows, single-column layout on iPhone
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

### Install on your own iPhone

You need a Mac with Xcode and an iPhone that supports Apple Intelligence (iPhone 15 Pro, 15 Pro Max, or iPhone 16 and later) on iOS 26 or later. A free Apple Account is enough.

1. On the iPhone, turn on Apple Intelligence in Settings and wait for the model download to finish.
2. In Xcode, open **Settings > Accounts** and add your Apple Account.
3. Open `eigooo.xcodeproj`, select the `eigooo` target, and under **Signing & Capabilities** choose your **Personal Team**. If Xcode says the bundle identifier is unavailable, change it to a unique one.
4. Connect the iPhone by cable and tap **Trust** on the phone.
5. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode** and restart. The option appears after the phone has been connected to Xcode.
6. Choose the iPhone as the run destination and press `Cmd+R`.
7. If iOS reports an untrusted developer, trust your account in **Settings > General > VPN & Device Management**, then open the app again.

With a free account the app stops opening after 7 days; connect the phone and press `Cmd+R` again to renew it. A paid Apple Developer Program membership removes the weekly renewal and allows distribution through TestFlight.

The CI artifact is a macOS app and cannot be installed on an iPhone.

### Run the macOS app built by CI (no Xcode needed)

Each CI run on `main` uploads a self-signed Release build of the macOS app as the `eigooo-macos.zip` artifact.

Download it from the latest successful run on `main`:

```sh
run_id=$(gh run list -R k-omotani/eigooo -w CI -b main -e push -s success -L 1 --json databaseId -q '.[0].databaseId // empty') &&
  [ -n "$run_id" ] &&
  gh run download "$run_id" -R k-omotani/eigooo -n eigooo-macos.zip &&
  open eigooo.app
```

`gh run download` extracts the zip, so `eigooo.app` appears in the current directory.

Every run, including pull requests, also uploads `eigooo-macos-adhoc.zip`. Only run it from pull requests you wrote yourself: an ad-hoc signature does not identify who built the app, and the Accessibility permission does not carry over to it.

If you download `eigooo-macos.zip` from the Actions page in a browser instead, unzip it and remove the quarantine attribute before opening. The app is self-signed, not notarized, so Gatekeeper blocks a browser-downloaded copy:

```sh
ditto -x -k eigooo-macos.zip .
xattr -dr com.apple.quarantine eigooo.app
open eigooo.app
```

### Convert selected text with Cmd+J (macOS)

While eigooo is running, select text in any app and press `Cmd+J`. eigooo comes to the front and converts it.

1. Press `Cmd+J` once. macOS asks for the Accessibility permission, which eigooo needs to copy the selection.
2. Turn on eigooo in **System Settings > Privacy & Security > Accessibility**.

Without the permission, eigooo converts the clipboard text instead, so `Cmd+C` then `Cmd+J` works.

If you granted the permission while eigooo was running, quit and reopen it once.

CI signs every `main` build with the same self-signed certificate, so the permission survives updates. The certificate lives in the `release` environment, which only `main` can use, and CI fails if a different one is used. To replace it, update both secrets and the expected fingerprint in `ci.yml`, then remove eigooo from the Accessibility list and add it again.

`Cmd+J` overrides the same shortcut in other apps, such as the panel toggle in VS Code. Turn it off with **File > ⌘J で選択した文章を変換**.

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
- The last 10 inputs and results are stored only on the device in a file excluded from backups; **履歴 > 履歴をすべて消去** deletes them
- Cmd+J reads the selection by copying it, then restores your previous clipboard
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
- Model quality, latency, and guardrail behavior can vary by device and OS/model version.
- There is no fallback bundled model yet. The `WritingEngine` boundary is in place so another local runtime can be added later if Foundation Models quality is insufficient.

See [docs/DESIGN.md](docs/DESIGN.md) for the design background.
