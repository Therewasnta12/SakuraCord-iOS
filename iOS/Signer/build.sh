#!/bin/bash
# Builds SakuraSigner.xcframework (iOS device and simulator) for the SakuraSigner package.
set -euo pipefail
cd "$(dirname "$0")"
TARGETS=(aarch64-apple-ios aarch64-apple-ios-sim)
# Match the app's deployment target so the linker does not warn about newer objects.
export IPHONEOS_DEPLOYMENT_TARGET=27.0
rustup target add "${TARGETS[@]}" >/dev/null
OUT=SakuraSigner.xcframework
rm -rf "$OUT"
ARGS=()
for t in "${TARGETS[@]}"; do
  cargo build --release --manifest-path sakura_signer/Cargo.toml --target "$t" --target-dir target
  ARGS+=(-library "target/$t/release/libsakura_signer.a" -headers sakura_signer/include)
done
# The headers sit in a folder named after the module: SwiftPM copies every binary target's headers into one
# include directory, so a top-level module.modulemap would clash with GatewayReceiver's.
xcodebuild -create-xcframework "${ARGS[@]}" -output "$OUT"
