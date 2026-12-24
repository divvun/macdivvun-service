# MacDivvun

System-wide spelling and grammar checking on macOS for the languages whose proofing tools are installed. Two programs:

- **MacDivvun.service** serves spelling and grammar to every app through `NSSpellServer`. macOS starts it when an app first needs it. It installs in `/Library/Services`.
- **MacDivvunPreferences.app** turns off individual grammar rules, language by language.

The checking is done by [divvun-runtime](https://github.com/divvun/divvun-runtime).

## Where languages come from

The proofing installers, built by [divvun-actions](https://github.com/divvun/divvun-actions), put one bundle per language in a Services folder:

```
/Library/Services/no.divvun.proofing.<tag>.bundle/
    Contents/Info.plist                  names the language to macOS
    Contents/Resources/<tag>.drb         what checks it
```

A bundle can hold more `.drb` files, one for each variant of the speller, such as `crk-Cans.drb` beside `crk.drb`. Each is a language of its own, by its name.

Both programs read `~/Library/Services` first and then `/Library/Services`. When a language is in both, the first is used. Installs, updates and removals are picked up within a few seconds.

- **macOS offers a language only if a bundle's Info.plist names it**, under `NSServices`, with `NSSpellChecker` and `NSPortName` set to `MacDivvun` and the `.drb`'s name in `NSLanguages`. MacDivvun cannot offer one by itself. A name there that has no `.drb`, such as `smj-SE`, is served by the bundle's main one, `<tag>.drb`. `/System/Library/CoreServices/pbs -read_bundle <bundle>` shows what macOS reads.
- **Spelling** uses the bundle's `speller` pipeline, or its default pipeline if it has none.
- **Grammar** uses the default pipeline. It is loaded in the background when an app first asks for grammar, which can take some seconds and hundreds of megabytes, and let go of after ten minutes unused. If it does not load, spelling goes on and the log says why. If it fails on a text, nothing is marked in that text, and it is loaded again for the next one.
- **Spellers from before the proofing bundles**, any `.bundle` with a `.zhfst` or `.bhfst` whose Info.plist offers a language in MacDivvun's name, are used for languages with no proofing bundle, or one that cannot spell.

## Building

Needs macOS with Xcode 26 or later, `xcodegen` and a Rust toolchain.

```sh
scripts/native.sh      # Divvun Runtime, for both architectures, into Vendor/
scripts/build.sh       # both programs, unsigned, into build/programs/
scripts/test.sh        # the tests
```

`Native/Cargo.lock` pins the commit of Divvun Runtime, and so of its Swift package. To move to its latest:

```sh
cargo update --manifest-path Native/Cargo.toml -p divvun-runtime
```

The speller (divvun-fst), cg3 and hfst are pinned by themselves. Give each the commit that Divvun Runtime's own `Cargo.lock` has, which is the one it is tested with:

```sh
cargo update --manifest-path Native/Cargo.toml -p divvun-fst --precise <commit>
cargo update --manifest-path Native/Cargo.toml -p cg3 --precise <commit>
cargo update --manifest-path Native/Cargo.toml -p hfst --precise <commit>
```

To try a checkout's changes before they land, run `DIVVUN_RUNTIME=<checkout> scripts/native.sh`.

To work in Xcode, run `scripts/native.sh`, then `xcodegen generate`, and open `MacDivvun.xcodeproj`. The project is generated from `project.yml`: edit that instead.

## Trying a build beside an installed MacDivvun

```sh
scripts/try.sh <folder of proofing bundles>
```

It offers those languages under a name that no installed bundle uses, so apps go on using the installed MacDivvun.

Xcode registers what it builds with LaunchServices, and macOS then prefers it to the installed MacDivvun. The scripts undo that. After building in Xcode itself, run `scripts/unregister.sh`.

## Releasing

1. `scripts/native.sh`
2. `MACDIVVUN_VERSION=<version> scripts/build.sh`
3. Sign `build/programs/MacDivvun.service` and `build/programs/MacDivvunPreferences.app` with a Developer ID Application certificate and the hardened runtime. Neither needs entitlements. Notarise and staple both.
4. `scripts/installer.sh`, which needs [outto](https://github.com/divvun/outto) on `PATH`. It packs both programs as `installer/outto.macos.toml` says, into `build/MacDivvun.app`.
5. Sign, notarise and staple `build/MacDivvun.app`.

The installer replaces MacDivvun 1.x in place and needs no restart.

## Logs

```sh
log show --predicate 'subsystem == "no.divvun.MacDivvun"' --info --last 1h
```

## License

Licensed under either of the [Apache License, Version 2.0](LICENSE-APACHE) or the [MIT license](LICENSE-MIT), at your option.
