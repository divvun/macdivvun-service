#!/bin/sh
# Runs the service's tests, on this Mac's architecture. scripts/native.sh has to
# have run.
set -eu
cd "$(dirname "$0")/.."
trap scripts/unregister.sh EXIT
xcodegen generate
xcodebuild \
    -project MacDivvun.xcodeproj \
    -scheme MacDivvun \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath build/derived \
    -clonedSourcePackagesDirPath build/spm \
    CODE_SIGNING_ALLOWED=NO \
    test
