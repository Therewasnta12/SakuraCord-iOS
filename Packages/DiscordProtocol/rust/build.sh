#!/bin/bash
# Builds GatewayReceiver.xcframework (iOS device, iOS simulator, macOS) for the DiscordProtocol package.
set -euo pipefail
cd "$(dirname "$0")"
TARGETS=(aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin)
rustup target add "${TARGETS[@]}" >/dev/null
OUT=GatewayReceiver.xcframework
rm -rf "$OUT"
ARGS=()
for t in "${TARGETS[@]}"; do
  cargo build --release --manifest-path gateway_receiver/Cargo.toml --target "$t" --target-dir target
  ARGS+=(-library "target/$t/release/libgateway_receiver.a" -headers gateway_receiver/include)
done
xcodebuild -create-xcframework "${ARGS[@]}" -output "$OUT"
