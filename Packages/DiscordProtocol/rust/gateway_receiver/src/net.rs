//! The Gateway WebSocket and the REST client. Both run on blocking sockets; Swift calls them from
//! background threads, so no async runtime is needed.

use std::io::{ErrorKind, Read};
use std::net::{Shutdown, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use rustls::{ClientConfig, ClientConnection, RootCertStore, StreamOwned};
use tungstenite::protocol::{CloseFrame, WebSocketConfig};
use tungstenite::{Error, Message, WebSocket};

type Tls = StreamOwned<ClientConnection, TcpStream>;

const POLL: Duration = Duration::from_millis(25);

fn tls_config() -> Arc<ClientConfig> {
    static CONFIG: OnceLock<Arc<ClientConfig>> = OnceLock::new();
    CONFIG
        .get_or_init(|| {
            let roots = RootCertStore { roots: webpki_roots::TLS_SERVER_ROOTS.to_vec() };
            let provider = Arc::new(rustls::crypto::ring::default_provider());
            Arc::new(
                ClientConfig::builder_with_provider(provider)
                    .with_safe_default_protocol_versions()
                    .expect("ring supports the default protocol versions")
                    .with_root_certificates(roots)
                    .with_no_client_auth(),
            )
        })
        .clone()
}

/// The Gateway URL has no path (`wss://host?v=9`), but a handshake request line needs one; URLSession adds it.
fn handshake_url(uri: &tungstenite::http::Uri) -> Option<String> {
    let target = uri.path_and_query().map_or("", |p| p.as_str());
    let separator = if target.starts_with('/') { "" } else { "/" };
    Some(format!("wss://{}{separator}{target}", uri.authority()?))
}

pub struct Socket {
    ws: Mutex<WebSocket<Tls>>,
    closed: AtomicBool,
    close_code: AtomicI32,
}

pub enum Received {
    Text(Vec<u8>),
    Binary(Vec<u8>),
    Closed,
    Failed,
}

impl Socket {
    pub fn connect(url: &str, max_message: usize) -> Option<Socket> {
        let uri: tungstenite::http::Uri = url.parse().ok()?;
        if uri.scheme_str() != Some("wss") {
            return None;
        }
        let host = uri.host()?.to_owned();
        let url = &handshake_url(&uri)?;
        let tcp = TcpStream::connect((host.as_str(), uri.port_u16().unwrap_or(443))).ok()?;
        tcp.set_nodelay(true).ok()?;
        tcp.set_read_timeout(Some(Duration::from_secs(20))).ok()?;
        tcp.set_write_timeout(Some(Duration::from_secs(20))).ok()?;
        let connection = ClientConnection::new(tls_config(), host.try_into().ok()?).ok()?;
        let config = WebSocketConfig::default().max_message_size(Some(max_message)).max_frame_size(Some(max_message));
        let (ws, _) = tungstenite::client::client_with_config(url, StreamOwned::new(connection, tcp), Some(config)).ok()?;
        ws.get_ref().sock.set_read_timeout(Some(POLL)).ok()?;
        Some(Socket { ws: Mutex::new(ws), closed: AtomicBool::new(false), close_code: AtomicI32::new(-1) })
    }

    /// Blocks until a data message arrives. The lock is dropped between polls so sends are never starved.
    pub fn receive(&self) -> Received {
        loop {
            if self.closed.load(Ordering::Acquire) {
                return Received::Closed;
            }
            let result = self.ws.lock().unwrap().read();
            match result {
                Ok(Message::Text(text)) => return Received::Text(text.as_bytes().to_vec()),
                Ok(Message::Binary(bytes)) => return Received::Binary(bytes.to_vec()),
                Ok(Message::Close(frame)) => {
                    self.close_code.store(frame.map_or(1005, |f| u16::from(f.code) as i32), Ordering::Release);
                    self.closed.store(true, Ordering::Release);
                    return Received::Closed;
                }
                Ok(_) => {}
                Err(Error::Io(e)) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
                Err(Error::ConnectionClosed | Error::AlreadyClosed) => {
                    self.closed.store(true, Ordering::Release);
                    return Received::Closed;
                }
                Err(_) => return if self.closed.load(Ordering::Acquire) { Received::Closed } else { Received::Failed },
            }
        }
    }

    pub fn send(&self, data: &[u8]) -> bool {
        !self.closed.load(Ordering::Acquire) && self.ws.lock().unwrap().send(Message::Binary(data.to_vec().into())).is_ok()
    }

    pub fn close(&self, code: u16) {
        if self.closed.swap(true, Ordering::AcqRel) {
            return;
        }
        self.close_code.store(code as i32, Ordering::Release);
        let mut ws = self.ws.lock().unwrap();
        let _ = ws.close(Some(CloseFrame { code: code.into(), reason: "".into() }));
        let _ = ws.flush();
        let _ = ws.get_ref().sock.shutdown(Shutdown::Both);
    }

    pub fn close_code(&self) -> i32 {
        self.close_code.load(Ordering::Acquire)
    }
}

pub struct HttpResponse {
    pub status: u16,
    pub headers: String,
    pub body: Vec<u8>,
}

pub enum HttpFailure {
    Invalid,
    TimedOut,
    Connection,
}

/// `headers` is `Name: value` lines. Redirects are followed and gzip is decoded; non-2xx statuses are returned, not raised.
pub fn http(method: &str, url: &str, headers: &str, body: &[u8], timeout: Duration) -> Result<HttpResponse, HttpFailure> {
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .http_status_as_error(false)
        .timeout_global(Some(timeout))
        .build()
        .into();
    let mut request = ureq::http::Request::builder().method(method).uri(url);
    for line in headers.lines() {
        let Some((name, value)) = line.split_once(':') else { continue };
        // The client negotiates gzip itself, so a caller's Accept-Encoding must not ask for formats it cannot decode.
        if !name.eq_ignore_ascii_case("accept-encoding") {
            request = request.header(name.trim(), value.trim());
        }
    }
    let request = request.body(body.to_vec()).map_err(|_| HttpFailure::Invalid)?;
    let response = agent.run(request).map_err(|e| match e {
        ureq::Error::Timeout(_) => HttpFailure::TimedOut,
        ureq::Error::BadUri(_) | ureq::Error::Http(_) | ureq::Error::InvalidProxyUrl => HttpFailure::Invalid,
        _ => HttpFailure::Connection,
    })?;
    let status = response.status().as_u16();
    let headers = response
        .headers()
        .iter()
        .filter_map(|(name, value)| Some(format!("{}: {}\n", name, value.to_str().ok()?)))
        .collect::<String>();
    let mut body = Vec::new();
    response
        .into_body()
        .into_with_config()
        .limit(512 * 1024 * 1024)
        .reader()
        .read_to_end(&mut body)
        .map_err(|e| if e.kind() == ErrorKind::TimedOut { HttpFailure::TimedOut } else { HttpFailure::Connection })?;
    Ok(HttpResponse { status, headers, body })
}

#[cfg(test)]
mod tests {
    #[test]
    fn handshake_url_gets_a_root_path() {
        let url = |s: &str| super::handshake_url(&s.parse().unwrap()).unwrap();
        assert_eq!(url("wss://gateway.discord.gg?v=9&encoding=etf"), "wss://gateway.discord.gg/?v=9&encoding=etf");
        assert_eq!(url("wss://gateway.discord.gg"), "wss://gateway.discord.gg/");
        assert_eq!(url("wss://h:8443/a?b=1"), "wss://h:8443/a?b=1");
    }
}
