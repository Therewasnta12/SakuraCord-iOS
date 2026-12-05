# Rust Gateway receiver

Branch `New-Network-Receiver` only. Every Gateway payload is parsed once by `gateway_receiver` (Rust, `serde_json`)
and handed to Swift as a flat buffer, instead of going through `JSONDecoder` and `JSONValue`'s `Codable` probing.

Build the xcframework before building the app (needs `rustup` and Xcode):

```bash
Packages/DiscordProtocol/rust/build.sh
```
