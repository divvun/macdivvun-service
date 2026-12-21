#!/bin/sh
# Runs the built service beside an installed MacDivvun, until interrupted.
#
#   scripts/try.sh <folder of proofing bundles> [vendor]
#
# It looks for languages only in that folder, and offers them as those of
# `vendor`, MacDivvunTest unless given, which no installed bundle names. So apps
# go on using the installed MacDivvun, and only something that asks for that
# vendor, as a test can, hears from this one. It reports no crashes.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SERVICES="$(cd "$1" && pwd)"

trap '"$ROOT/scripts/unregister.sh"' EXIT
trap 'kill "$SERVICE" 2>/dev/null' INT TERM
MACDIVVUN_VENDOR="${2:-MacDivvunTest}" MACDIVVUN_SERVICES="$SERVICES" \
    "$ROOT/build/programs/MacDivvun.service/Contents/MacOS/MacDivvun" &
SERVICE=$!
wait "$SERVICE"
