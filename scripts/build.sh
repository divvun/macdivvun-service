#!/bin/sh
# Builds both programs, unsigned and for both architectures, into build/programs.
#
#   MACDIVVUN_VERSION   what they say their version is; project.yml's if unset
#
# scripts/native.sh has to have run.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ ! -f Vendor/lib/libdivvun_runtime.a ]; then
    echo "Vendor/lib/libdivvun_runtime.a is missing: run scripts/native.sh first." >&2
    exit 1
fi

# macOS prefers the higher build number when it finds two copies of a program, so
# it always grows, and is above 1.x's 5.
BUILD="$(TZ=UTC git log -1 --date=format-local:%Y%m%d.%H%M --format=%cd)"
set -- "CURRENT_PROJECT_VERSION=$BUILD"
if [ -n "${MACDIVVUN_VERSION:-}" ]; then
    set -- "$@" "MARKETING_VERSION=${MACDIVVUN_VERSION#v}"
fi

xcodegen generate

PROGRAMS="$ROOT/build/programs"
rm -rf "$PROGRAMS"
mkdir -p "$PROGRAMS"
for scheme in MacDivvun MacDivvunPreferences; do
    xcodebuild \
        -project MacDivvun.xcodeproj \
        -scheme "$scheme" \
        -configuration Release \
        -destination generic/platform=macOS \
        -derivedDataPath build/derived \
        -clonedSourcePackagesDirPath build/spm \
        CODE_SIGNING_ALLOWED=NO \
        "$@" \
        build
done
ditto build/derived/Build/Products/Release/MacDivvun.service "$PROGRAMS/MacDivvun.service"
ditto build/derived/Build/Products/Release/MacDivvunPreferences.app "$PROGRAMS/MacDivvunPreferences.app"

# Sentry is linked in statically. What Xcode embeds besides is an empty shell of
# its framework, whose symlinks outto packs as copies, which breaks its signature.
rm -rf "$PROGRAMS/MacDivvun.service/Contents/Frameworks"

"$ROOT/scripts/unregister.sh"
echo "Built $PROGRAMS"
