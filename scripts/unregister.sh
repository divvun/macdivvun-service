#!/bin/sh
# Takes everything under build/ out of LaunchServices. Xcode registers what it
# builds, and macOS then starts that in place of the MacDivvun that is installed.
set -eu
BUILD="$(cd "$(dirname "$0")/../build" && pwd)"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

find "$BUILD" -name 'MacDivvun*.service' -prune -print -o -name 'MacDivvun*.app' -prune -print |
    while read -r program; do
        "$LSREGISTER" -u "$program" 2>/dev/null || true
    done
