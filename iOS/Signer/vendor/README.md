# Vendored signer crates

`sakura_signer/Cargo.toml` replaces these crates through `[patch.crates-io]`. Each is the crates.io release named
below, changed to move the signer off `rsa` 0.9, which is open to the Marvin timing attack
([GHSA-c38w-74pg-36hr](https://github.com/advisories/GHSA-c38w-74pg-36hr)). Delete a copy, and its patch line, once
an upstream release depends on `rsa` 0.10.

| Crate | Release | Change |
| --- | --- | --- |
| `apple-codesign-quick` (LGPL-2.1-or-later) | 0.1.0 | `rsa` 0.10, `cms` 0.3, `x509-cert` 0.3, `der` 0.8 |
| `idevice` (MIT) | 0.1.68 | `rsa` 0.10, `x509-cert` 0.3, `der` 0.8; pairing uses `rand_core` 0.6 directly; the TLS-PSK IV comes straight from `rand::random`. The `pair` feature, unused by the signer, is not ported and does not build. |
| `isideload` (MIT) | 0.6.0 | `rsa` 0.10, `x509-cert` 0.3, `rand` 0.10; the SRP password key comes straight from `pbkdf2_array`; a refused GrandSlam request keeps Apple's response body in the error; `SideloaderBuilder::identity` signs with an imported certificate held in memory, on that certificate's team; the anisette v3 HTTP client times out after 30 seconds |
| `srp` (MIT or Apache-2.0) | 0.7.0-rc.3 | Compares proofs as byte slices, which `cms` 0.3's `hybrid-array` features otherwise make ambiguous; upstream tests removed |
