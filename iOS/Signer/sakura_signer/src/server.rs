//! An anisette v3 server on the loopback interface, alive only while a signing run needs it.

use crate::adi::Adi;
use base64::prelude::*;
use futures_util::{SinkExt, StreamExt};
use serde_json::{Value, json};
use std::sync::{Arc, Mutex};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};
use tokio_tungstenite::tungstenite::Message;

type Failure = Box<dyn std::error::Error + Send + Sync>;
type SharedAdi = Arc<Mutex<Adi>>;

pub struct AnisetteServer {
    pub url: String,
    task: tokio::task::JoinHandle<()>,
}

impl Drop for AnisetteServer {
    fn drop(&mut self) {
        self.task.abort();
    }
}

impl AnisetteServer {
    pub async fn start(adi: Adi) -> std::io::Result<AnisetteServer> {
        let listener = TcpListener::bind(("127.0.0.1", 0)).await?;
        let url = format!("http://127.0.0.1:{}", listener.local_addr()?.port());
        let adi = Arc::new(Mutex::new(adi));
        let task = tokio::spawn(async move {
            while let Ok((stream, _)) = listener.accept().await {
                let adi = adi.clone();
                tokio::spawn(async move {
                    if let Err(error) = handle(stream, adi).await {
                        tracing::warn!("anisette request failed: {error}");
                    }
                });
            }
        });
        Ok(AnisetteServer { url, task })
    }
}

/// Runs interpreter work off the async threads.
async fn with_adi<T: Send + 'static>(adi: &SharedAdi, work: impl FnOnce(&mut Adi) -> Result<T, String> + Send + 'static) -> Result<T, String> {
    let adi = adi.clone();
    tokio::task::spawn_blocking(move || work(&mut adi.lock().unwrap_or_else(|poisoned| poisoned.into_inner())))
        .await
        .map_err(|error| error.to_string())?
}

fn identifier(value: &Value) -> Option<[u8; 16]> {
    BASE64_STANDARD.decode(value["identifier"].as_str()?).ok()?.get(..16)?.try_into().ok()
}

fn base64_field(value: &Value, key: &str) -> Result<Vec<u8>, String> {
    let text = value[key].as_str().ok_or_else(|| format!("missing {key}"))?;
    BASE64_STANDARD.decode(text).map_err(|error| format!("{key} is not base64: {error}"))
}

async fn handle(mut stream: TcpStream, adi: SharedAdi) -> Result<(), Failure> {
    const UPGRADE: &[u8] = b"GET /v3/provisioning_session";
    let mut start = [0u8; UPGRADE.len()];
    loop {
        stream.readable().await?;
        let seen = stream.peek(&mut start).await?;
        if seen == 0 {
            return Ok(());
        }
        if seen == start.len() || start[..seen].contains(&b'\n') {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(2)).await;
    }
    if start == UPGRADE {
        return provision(stream, adi).await;
    }

    let mut request = Vec::new();
    let header_end = loop {
        if let Some(position) = request.windows(4).position(|window| window == b"\r\n\r\n") {
            break position + 4;
        }
        let mut chunk = [0u8; 4096];
        let count = stream.read(&mut chunk).await?;
        if count == 0 || request.len() > 1 << 20 {
            return Ok(());
        }
        request.extend_from_slice(&chunk[..count]);
    };
    let head = String::from_utf8_lossy(&request[..header_end]).to_string();
    let length = head
        .lines()
        .find_map(|line| line.split_once(':').filter(|(name, _)| name.eq_ignore_ascii_case("content-length")).and_then(|(_, value)| value.trim().parse::<usize>().ok()))
        .unwrap_or(0)
        .min(1 << 20);
    while request.len() < header_end + length {
        let mut chunk = [0u8; 4096];
        let count = stream.read(&mut chunk).await?;
        if count == 0 {
            return Ok(());
        }
        request.extend_from_slice(&chunk[..count]);
    }
    let path = head.split_whitespace().nth(1).unwrap_or("");
    let reply = match path {
        "/v3/client_info" => json!({
            "client_info": "<MacBookPro13,2> <macOS;13.1;22C65> <com.apple.AuthKit/1 (com.apple.dt.Xcode/3594.4.19)>",
            "user_agent": "akd/1.0 CFNetwork/808.1.4",
        }),
        "/v3/get_headers" => {
            let body: Value = serde_json::from_slice(&request[header_end..header_end + length]).unwrap_or(Value::Null);
            let result = match (identifier(&body), base64_field(&body, "adi_pb")) {
                (Some(identifier), Ok(adi_pb)) => with_adi(&adi, move |adi| adi.one_time_password(&identifier, &adi_pb)).await,
                (None, _) => Err("missing identifier".to_string()),
                (_, Err(error)) => Err(error),
            };
            match result {
                Ok((machine_id, password)) => json!({
                    "result": "Headers",
                    "X-Apple-I-MD": BASE64_STANDARD.encode(password),
                    "X-Apple-I-MD-M": BASE64_STANDARD.encode(machine_id),
                    "X-Apple-I-MD-RINFO": "17106176",
                }),
                Err(message) => json!({ "result": "GetHeadersError", "message": message }),
            }
        }
        _ => {
            stream.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").await?;
            return Ok(());
        }
    };
    let body = reply.to_string();
    let response = format!("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
    stream.write_all(response.as_bytes()).await?;
    stream.shutdown().await?;
    Ok(())
}

/// The provisioning conversation: the client relays between this library and Apple.
async fn provision(stream: TcpStream, adi: SharedAdi) -> Result<(), Failure> {
    let mut socket = tokio_tungstenite::accept_async(stream).await?;
    async fn exchange(socket: &mut tokio_tungstenite::WebSocketStream<TcpStream>, message: Value) -> Result<Value, Failure> {
        socket.send(Message::text(message.to_string())).await?;
        loop {
            match socket.next().await.ok_or("provisioning client disconnected")?? {
                Message::Text(text) => return Ok(serde_json::from_str(text.as_str())?),
                Message::Close(_) => return Err("provisioning client disconnected".into()),
                _ => {}
            }
        }
    }

    let reply = exchange(&mut socket, json!({ "result": "GiveIdentifier" })).await?;
    let Some(identifier) = identifier(&reply) else {
        socket.send(Message::text(json!({ "result": "InvalidIdentifier" }).to_string())).await?;
        return Ok(());
    };
    let reply = exchange(&mut socket, json!({ "result": "GiveStartProvisioningData" })).await?;
    let started = match base64_field(&reply, "spim") {
        Ok(spim) => with_adi(&adi, move |adi| adi.start_provisioning(&identifier, &spim)).await,
        Err(error) => Err(error),
    };
    let (cpim, session) = match started {
        Ok(started) => started,
        Err(message) => {
            socket.send(Message::text(json!({ "result": "StartProvisioningError", "message": message }).to_string())).await?;
            return Ok(());
        }
    };
    let reply = exchange(&mut socket, json!({ "result": "GiveEndProvisioningData", "cpim": BASE64_STANDARD.encode(cpim) })).await?;
    let finished = match (base64_field(&reply, "ptm"), base64_field(&reply, "tk")) {
        (Ok(ptm), Ok(tk)) => with_adi(&adi, move |adi| adi.end_provisioning(&identifier, session, &ptm, &tk)).await,
        (Err(error), _) | (_, Err(error)) => Err(error),
    };
    let last = match finished {
        Ok(adi_pb) => json!({ "result": "ProvisioningSuccess", "adi_pb": BASE64_STANDARD.encode(adi_pb) }),
        Err(message) => json!({ "result": "EndProvisioningError", "message": message }),
    };
    socket.send(Message::text(last.to_string())).await?;
    socket.close(None).await.ok();
    Ok(())
}
