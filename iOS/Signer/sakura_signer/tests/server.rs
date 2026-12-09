//! Drives the loopback anisette server over real sockets, with a stand-in for Apple's library.
//! Needs SIGNER_GUEST_DIR (see tests/guest/build.sh); skipped otherwise.

use base64::prelude::*;
use futures_util::{SinkExt, StreamExt};
use sakura_signer::{adi::Adi, server::AnisetteServer};
use serde_json::{Value, json};
use std::path::PathBuf;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio_tungstenite::tungstenite::Message;

async fn post(url: &str, path: &str, body: &Value) -> Value {
    let mut stream = tokio::net::TcpStream::connect(url.trim_start_matches("http://")).await.unwrap();
    let body = body.to_string();
    stream.write_all(format!("POST {path} HTTP/1.1\r\nHost: localhost\r\ncontent-length: {}\r\n\r\n{body}", body.len()).as_bytes()).await.unwrap();
    let mut response = String::new();
    stream.read_to_string(&mut response).await.unwrap();
    serde_json::from_str(response.split("\r\n\r\n").nth(1).unwrap()).unwrap()
}

#[test]
fn provisions_and_serves_headers() {
    let Ok(dir) = std::env::var("SIGNER_GUEST_DIR") else {
        eprintln!("SIGNER_GUEST_DIR not set; skipping");
        return;
    };
    let dir = PathBuf::from(dir);
    let state = dir.join("anisette-state");
    let _ = std::fs::remove_dir_all(&state);
    tokio::runtime::Runtime::new().unwrap().block_on(async {
        let server = AnisetteServer::start(Adi::new(&dir.join("fake"), &state).unwrap()).await.unwrap();
        let identifier: [u8; 16] = *b"\x01\x23\x45\x67\x89\xab\xcd\xef\x10\x32\x54\x76\x98\xba\xdc\xfe";
        let identifier_b64 = BASE64_STANDARD.encode(identifier);

        // Before provisioning, the server must report ADI's "not provisioned" code.
        let early = post(&server.url, "/v3/get_headers", &json!({ "identifier": identifier_b64, "adi_pb": "" })).await;
        assert_eq!(early["result"], "GetHeadersError");

        let (mut socket, _) = tokio_tungstenite::connect_async(format!("{}/v3/provisioning_session", server.url.replace("http", "ws"))).await.unwrap();
        let mut next = async |socket: &mut tokio_tungstenite::WebSocketStream<_>| -> Value {
            let Message::Text(text) = socket.next().await.unwrap().unwrap() else { panic!("expected text") };
            serde_json::from_str(text.as_str()).unwrap()
        };
        assert_eq!(next(&mut socket).await["result"], "GiveIdentifier");
        socket.send(Message::text(json!({ "identifier": identifier_b64 }).to_string())).await.unwrap();
        assert_eq!(next(&mut socket).await["result"], "GiveStartProvisioningData");
        socket.send(Message::text(json!({ "spim": BASE64_STANDARD.encode(b"abcdef") }).to_string())).await.unwrap();
        let reply = next(&mut socket).await;
        assert_eq!(reply["result"], "GiveEndProvisioningData");
        // The stand-in answers with the 16-character identifier followed by the reversed input.
        assert_eq!(BASE64_STANDARD.decode(reply["cpim"].as_str().unwrap()).unwrap(), b"01234567-89AB-CDfedcba");
        socket.send(Message::text(json!({ "ptm": BASE64_STANDARD.encode(b"PTM"), "tk": BASE64_STANDARD.encode(b"TK") }).to_string())).await.unwrap();
        let reply = next(&mut socket).await;
        assert_eq!(reply["result"], "ProvisioningSuccess");
        assert_eq!(BASE64_STANDARD.decode(reply["adi_pb"].as_str().unwrap()).unwrap(), b"PTMTK");

        let headers = post(&server.url, "/v3/get_headers", &json!({ "identifier": identifier_b64, "adi_pb": BASE64_STANDARD.encode(b"\x00\x0f\xf0") })).await;
        assert_eq!(headers["result"], "Headers", "{headers}");
        assert_eq!(BASE64_STANDARD.decode(headers["X-Apple-I-MD"].as_str().unwrap()).unwrap(), b"\xff\xf0\x0f");
        assert_eq!(BASE64_STANDARD.decode(headers["X-Apple-I-MD-M"].as_str().unwrap()).unwrap(), b"MID:01234567-89AB-CD");
        assert_eq!(headers["X-Apple-I-MD-RINFO"], "17106176");

        // Dropping the server closes the port.
        let url = server.url.clone();
        drop(server);
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        assert!(tokio::net::TcpStream::connect(url.trim_start_matches("http://")).await.is_err());
    });
}
