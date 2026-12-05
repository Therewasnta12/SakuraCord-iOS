# Rust Gateway receiver

Branch `New-Network-Receiver` only. `gateway_receiver` (Rust) is the network stack (receive, send, REST):

- **Stream decompression:** the connection's zlib-stream or zstd-stream context lives in Rust (`flate2`, `zstd`),
  replacing the Swift `Compression` / `libzstd` decoders in `GatewayPayloadFramer`.
- **JSON parsing:** each payload is parsed once by `serde_json` and handed to Swift as a flat buffer, instead of
  going through `JSONDecoder` and `JSONValue`'s `Codable` probing.
- **Gateway WebSocket:** `rustls` + `tungstenite` connect, receive and send frames (`RustGatewayTransport`),
  replacing `URLSessionWebSocketTask` for the default transport.
- **REST:** `ureq` (rustls, gzip) executes requests (`RustHTTPClient`). Uploads and sessions injected with stub
  `URLProtocol`s (tests) stay on `URLSession`.

Build the xcframework before building the app (needs `rustup` and Xcode):

```bash
Packages/DiscordProtocol/rust/build.sh
```
