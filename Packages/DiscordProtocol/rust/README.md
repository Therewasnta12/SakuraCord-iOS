# Rust Gateway receiver

Branch `perf/rust-networking` only. `gateway_receiver` (Rust) is an opt-in network stack (receive, send, REST),
turned on with **Settings › About › Rust Networking (Beta)**. The choice is read once per launch, so the app
restarts to switch; with it off, every path below uses the standard Swift implementation:

- **Stream decompression:** the connection's zlib-stream or zstd-stream context lives in Rust (`flate2`, `zstd`),
  replacing the Swift `Compression` / `libzstd` decoders in `GatewayPayloadFramer`. Each payload is inflated
  straight into the buffer Swift receives, and Swift wraps it in `Data` without copying.
- **JSON parsing:** each payload is transcoded by `serde_json` straight into a flat buffer for Swift, with no
  intermediate tree, instead of going through `JSONDecoder` and `JSONValue`'s `Codable` probing.
- **Gateway WebSocket:** `rustls` + `tungstenite` connect, receive and send frames (`RustGatewayTransport`),
  replacing `URLSessionWebSocketTask`. The receiver sleeps in `poll(2)` outside the
  socket lock, so frames and sends go through immediately with no polling interval or idle wakeups.
- **REST:** one process-wide `ureq` agent (rustls, gzip) keeps a pool of live TLS connections (`RustHTTPClient`),
  so requests skip the TCP and TLS handshakes. Uploads and sessions injected with stub `URLProtocol`s (tests)
  stay on `URLSession`.

Build the xcframework before building the app (needs `rustup` and Xcode):

```bash
Packages/DiscordProtocol/rust/build.sh
```
