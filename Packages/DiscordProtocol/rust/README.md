# Rust Gateway receiver

Branch `New-Network-Receiver` only. `gateway_receiver` (Rust) is the Gateway's receive path:

- **Stream decompression:** the connection's zlib-stream or zstd-stream context lives in Rust (`flate2`, `zstd`),
  replacing the Swift `Compression` / `libzstd` decoders in `GatewayPayloadFramer`.
- **JSON parsing:** each payload is parsed once by `serde_json` and handed to Swift as a flat buffer, instead of
  going through `JSONDecoder` and `JSONValue`'s `Codable` probing.

Build the xcframework before building the app (needs `rustup` and Xcode):

```bash
Packages/DiscordProtocol/rust/build.sh
```
