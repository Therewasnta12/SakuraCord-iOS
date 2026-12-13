# Rust Gateway receiver

`gateway_receiver` (Rust) is an opt-in network stack (Gateway WebSocket, stream decompression, ETF and JSON decoding),
turned on with **Settings › Experimental › Rust Networking (Beta)**, also listed under About. The choice is read once per launch, so the app
restarts to switch; with it off, every path below uses the standard Swift implementation:

- **Stream decompression:** the connection's zlib-stream or zstd-stream context lives in Rust (`flate2`, `zstd`),
  replacing the Swift `Compression` / `libzstd` decoders in `GatewayPayloadFramer`. Each payload is inflated
  straight into the buffer Swift receives, and Swift wraps it in `Data` without copying. Measured on par with
  the Swift decoders (both end in libzstd), so this is not where the speed-up comes from.
- **ETF and JSON parsing:** the desktop Gateway sends ETF, which `etf.rs` transcodes (mirroring `ETFParser`) and
  `serde_json` does for JSON, both straight into one flat buffer, with no intermediate tree. Payloads Rust declines
  (malformed, an integer beyond a double, a float map key) fall back to the Swift parsers, which stay the authority.
  Large arrays (READY, GUILD_CREATE) are turned into `JSONValue`s on every core.
- **REST decode:** with the switch on, `decodedResponse` parses the body in Rust and `FlatBufferDecoder` decodes DTOs
  straight from the flat buffer (containers carry their byte size, so unread fields are skipped, not walked). Opening
  a channel is mostly this decode. Any failure re-decodes with `JSONDecoder`.
- **Gateway WebSocket:** `rustls` + `tungstenite` connect, receive and send frames (`RustGatewayTransport`),
  replacing `URLSessionWebSocketTask`. The receiver sleeps in `poll(2)` outside the
  socket lock, so frames and sends go through immediately with no polling interval or idle wakeups. Connect-to-HELLO
  time matches URLSession's.
- **REST transport stays on URLSession.** A pooled HTTP/1.1 `ureq` client was measured against discord.com and was
  slower per request (about 33-36 ms against 29 ms) and much slower on a burst of 10 parallel requests, which is what
  opening a channel sends, because URLSession multiplexes them over one HTTP/2 connection.

Measure the decode paths on the host (release build, interleaved runs, medians):

```bash
SAKURACORD_NETWORK_BENCH=1 swift test -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG --filter networkStackBenchmark
```

To run the existing package tests with the switch on, `defaults write swiftpm-testing-helper rustNetworkingEnabled -bool YES`
first and `defaults delete swiftpm-testing-helper` after.

Build the xcframework before building the app (needs `rustup` and Xcode):

```bash
Packages/DiscordProtocol/rust/build.sh
```
