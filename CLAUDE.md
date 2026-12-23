# MacDivvun

README.md says what the two programs do, where languages come from, how to build, try and release. This file is what to know before editing.

## Layout

- `Sources/Service/`: MacDivvun.service, a background `NSApplication` hosting `NSSpellServer`.
  - `MacDivvunApp.swift`: the app delegate. Registers each language's names with macOS, watches the Services folders, holds the status item and the feedback overlay. `Info.plist`'s `NSPrincipalClass` names `MacDivvunRunner`.
  - `InstalledLanguage.swift`, `OldSpellerBundle.swift`: what is installed for each language, and the names macOS may ask for it by.
  - `Proofers.swift`: a `Proofer` for each installed language, by name. Keeps what an unchanged language has open.
  - `Proofer.swift`: which of a language's files answers what, opened when first asked for. `TextChecker.swift` holds the default pipeline, and `Checked.swift` what was found last.
  - `Worker.swift`: keeps answers within the time macOS waits.
  - `Engine.swift`: the only file that opens pipelines. The tests have a fake one.
  - `SpellServerDelegate.swift`: answers macOS in its own terms.
  - `AccessibilityClient.swift`, `MarkObserver.swift`, `FeedbackOverlay.swift`: the "Report" button beside a marked word.
- `Sources/Preferences/`: MacDivvunPreferences.app, SwiftUI. Also shows the feedback form, for `macdivvun://feedback/…` URLs from the service.
- `Sources/Shared/`: in both programs. `ProofingBundle.swift` is the only code that finds bundles.
- `Native/`: a Rust static library: Divvun Runtime's C interface and a reader for the old spellers. `Cargo.lock` pins the runtime.
- `scripts/`: README.md says what each is for. `unregister.sh` matters: a build that stays registered with LaunchServices is started in place of the installed MacDivvun.
- `Tests/`: the service's tests. `cargo run --example fixtures`, in `Native/`, writes `Tests/Fixtures`.
- `installer/outto.macos.toml`: the installer.

## What macOS expects

- It lists a language, and asks for it, only if `pbs` found it in an Info.plist under `NSServices`. `registerLanguage(_:byVendor:)` alone makes nothing visible, and `*` in `NSLanguages` works only for Apple's OpenSpell. The name registered must be the one in the plist, letter for letter.
- It finds the service by the port name `<language> (MacDivvun)_OpenStep`, and starts it by the name in `NSPortName`. Don't rename the program.
- It calls the delegate on the main thread, one question at a time, and waits about half a second. Without an answer it drops the whole service, every language with it. So nothing slow runs there: see `Worker`.
- The first question about a language after the service starts gets no answer. That is macOS connecting, and happens with any spell server.
- Grammar errors are returned a sentence at a time, and each detail's range counts from the start of that sentence.

## What the runtime expects

- A command's settings go under its id in the pipeline: `speller` for `spell.suggest`, `suggestions` for `divvun.suggest`.
- `fromBundle` opens a `.drb`. `fromPath` is for an unpacked one.
- `spell.suggest` counts in bytes of UTF-8, and `divvun.suggest` in UTF-16 code units when asked for `utf-16`. `NSRange` is in UTF-16.
- Checking a word takes about 0.05 ms and suggesting for it up to about 150 ms, so a check asks for no suggestions. `search_budget` is what keeps it to that: without one, Lule Sámi takes a second.
- A command that panics takes its thread with it, and the bundle's pipelines all fail after that, until the bundle is opened again.

## Rules

- `Tests/InstalledTests.swift` writes out the path the proofing installers use. If it has to change, every program that reads the bundles does too.
- `MacDivvun.xcodeproj` is generated. Edit `project.yml`.
- `FEEDBACK_ENDPOINT` in `project.yml` is empty because there is no server for reports yet. Setting it turns on every part of the feedback feature.
- What a user writes is private: log no text, word or suggestion publicly.
- Delete code rather than commenting it out or marking it deprecated.
- Comment only what the code cannot say.
