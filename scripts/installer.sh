#!/bin/sh
# Packs what is in build/programs into the installer, build/MacDivvun.app, with
# outto, which has to be on PATH.
#
#   scripts/installer.sh [outto build options]
#
# Sign and notarise the two programs before this, and the installer after it. A
# signature is checked here, so that an unsigned program is not packed unnoticed;
# MACDIVVUN_UNSIGNED=1 packs one anyway, for a try.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROGRAMS="$ROOT/build/programs"

for program in MacDivvun.service MacDivvunPreferences.app; do
    if [ "${MACDIVVUN_UNSIGNED:-}" != 1 ]; then
        codesign --verify --strict --deep "$PROGRAMS/$program"
        # Without the hardened runtime, Apple does not notarise the program.
        if ! codesign --display --verbose=2 "$PROGRAMS/$program" 2>&1 | grep -q 'flags=.*runtime'; then
            echo "$program is not signed with the hardened runtime." >&2
            exit 1
        fi
    fi
done

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PROGRAMS/MacDivvun.service/Contents/Info.plist")"
sed "s/@VERSION@/$VERSION/" "$ROOT/installer/outto.macos.toml" > "$ROOT/build/outto.toml"

rm -rf "$ROOT/build/MacDivvun.app"
outto build \
    --config "$ROOT/build/outto.toml" \
    --source "$PROGRAMS" \
    --output "$ROOT/build/MacDivvun.app" \
    --compress \
    "$@"
echo "Built $ROOT/build/MacDivvun.app, version $VERSION"
