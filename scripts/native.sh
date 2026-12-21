#!/bin/sh
# Builds what the Xcode project links and imports, for Apple silicon and Intel:
#
#   Vendor/lib/libdivvun_runtime.a   Native/, with Divvun Runtime in it
#   Vendor/DivvunRuntime             Divvun Runtime's Swift package
#
# Both are of the commit that Native/Cargo.lock names, so nothing depends on a
# checkout beside this one. To try a checkout's changes before they land, name it
# in DIVVUN_RUNTIME; Cargo.lock is then left as it is.
#
# Needs a Rust toolchain. Only builds again what has changed.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGETS="aarch64-apple-darwin x86_64-apple-darwin"
OUT="$ROOT/build/native"

if command -v rustup >/dev/null; then
    # shellcheck disable=SC2086
    rustup target add $TARGETS
fi

# Cargo reads Native/.cargo/config.toml only from inside Native.
if [ -n "${DIVVUN_RUNTIME:-}" ]; then
    RUNTIME="$(cd "$DIVVUN_RUNTIME" && pwd)"
    mkdir -p "$ROOT/build/native-local"
    rsync -a --delete --exclude Cargo.lock "$ROOT/Native/" "$ROOT/build/native-local/"
    cp "$RUNTIME/Cargo.lock" "$ROOT/build/native-local/Cargo.lock"
    cd "$ROOT/build/native-local"
    set -- --config "patch.\"https://github.com/divvun/divvun-runtime\".divvun-runtime.path=\"$RUNTIME\""
else
    cd "$ROOT/Native"
    set -- --locked
    RUNTIME="$(cargo metadata "$@" --format-version 1 | xcrun python3 -c '
import json, os, sys
packages = json.load(sys.stdin)["packages"]
print(next(os.path.dirname(p["manifest_path"]) for p in packages if p["name"] == "divvun-runtime"))
')"
fi

LIBS=""
for target in $TARGETS; do
    cargo build "$@" --release --target "$target" --target-dir "$OUT"
    LIBS="$LIBS $OUT/$target/release/libmacdivvun_native.a"
done

mkdir -p "$ROOT/Vendor/lib"
# shellcheck disable=SC2086
lipo -create $LIBS -output "$ROOT/Vendor/lib/libdivvun_runtime.a"

rm -rf "$ROOT/Vendor/DivvunRuntime"
rsync -aL --exclude .build "$RUNTIME/bindings/swift/" "$ROOT/Vendor/DivvunRuntime/"
