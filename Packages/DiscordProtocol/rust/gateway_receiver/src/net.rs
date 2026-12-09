//! The Gateway WebSocket and the REST client. Both run on blocking calls; Swift drives them from
//! background threads, so no async runtime is needed.

use std::io::{ErrorKind, Read};
use std::net::{Shutdown, TcpStream};
use std::os::fd::AsRawFd;
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use rustls::{ClientConfig, ClientConnection, RootCertStore, StreamOwned};
use tungstenite::protocol::{CloseFrame, WebSocketConfig};
use tungstenite::{Error, Message, WebSocket};

type Tls = StreamOwned<ClientConnection, TcpStream>;

const CONNECT_TIMEOUT: Duration = Duration::from_secs(20);
/// Upper bound on one idle wait, so a socket closed from another thread is noticed even if the kernel stays quiet.
const IDLE_WAKE_MS: i32 = 1000;

fn tls_config() -> Arc<ClientConfig> {
    static CONFIG: OnceLock<Arc<ClientConfig>> = OnceLock::new();
    CONFIG
        .get_or_init(|| {
            let roots = RootCertStore { roots: webpki_roots::TLS_SERVER_ROOTS.to_vec() };
            let provider = Arc::new(rustls::crypto::ring::default_provider());
            // Shared for the process, so reconnects resume the TLS session instead of a full handshake.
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

fn connect_tcp(host: &str, port: u16) -> Option<TcpStream> {
    use std::net::ToSocketAddrs;
    // Try every resolved address (IPv6 and IPv4) with a bounded timeout instead of hanging on a dead one.
    (host, port).to_socket_addrs().ok()?.find_map(|addr| TcpStream::connect_timeout(&addr, CONNECT_TIMEOUT).ok())
}

/// Waits until `fd` is readable (or `events`), at most `timeout_ms`.
fn wait(fd: i32, events: libc::c_short, timeout_ms: i32) {
    let mut pfd = libc::pollfd { fd, events, revents: 0 };
    unsafe { libc::poll(&mut pfd, 1, timeout_ms) };
}

pub struct Socket {
    ws: Mutex<WebSocket<Tls>>,
    fd: i32,
    closed: AtomicBool,
    close_code: AtomicI32,
}

pub enum Received {
    Text(Vec<u8>),
    Binary(Vec<u8>),
    Closed,
    Failed,
}

fn is_would_block(error: &Error) -> bool {
    matches!(error, Error::Io(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut))
}

impl Socket {
    pub fn connect(url: &str, max_message: usize) -> Option<Socket> {
        let uri: tungstenite::http::Uri = url.parse().ok()?;
        if uri.scheme_str() != Some("wss") {
            return None;
        }
        let host = uri.host()?.to_owned();
        let url = &handshake_url(&uri)?;
        let tcp = connect_tcp(&host, uri.port_u16().unwrap_or(443))?;
        tcp.set_nodelay(true).ok()?;
        tcp.set_read_timeout(Some(CONNECT_TIMEOUT)).ok()?;
        tcp.set_write_timeout(Some(CONNECT_TIMEOUT)).ok()?;
        let connection = ClientConnection::new(tls_config(), host.try_into().ok()?).ok()?;
        let config = WebSocketConfig::default().max_message_size(Some(max_message)).max_frame_size(Some(max_message));
        let (ws, _) = tungstenite::client::client_with_config(url, StreamOwned::new(connection, tcp), Some(config)).ok()?;
        let tcp = &ws.get_ref().sock;
        // From here reads never block while holding the lock: the receiver sleeps in poll(2) without it,
        // so a send goes out at once instead of waiting for a read timeout.
        tcp.set_nonblocking(true).ok()?;
        let fd = tcp.as_raw_fd();
        Some(Socket { ws: Mutex::new(ws), fd, closed: AtomicBool::new(false), close_code: AtomicI32::new(-1) })
    }

    /// Blocks until a data message arrives, waking as soon as bytes reach the socket.
    pub fn receive(&self) -> Received {
        loop {
            if self.closed.load(Ordering::Acquire) {
                return Received::Closed;
            }
            // rustls may already hold decrypted bytes, so always try a read before sleeping on the socket.
            let result = self.ws.lock().unwrap().read();
            match result {
                Ok(Message::Text(text)) => return Received::Text(Vec::from(tungstenite::Bytes::from(text))),
                Ok(Message::Binary(bytes)) => return Received::Binary(Vec::from(bytes)),
                Ok(Message::Close(frame)) => {
                    self.close_code.store(frame.map_or(1005, |f| u16::from(f.code) as i32), Ordering::Release);
                    self.closed.store(true, Ordering::Release);
                    return Received::Closed;
                }
                Ok(_) => {}
                Err(ref e) if is_would_block(e) => wait(self.fd, libc::POLLIN, IDLE_WAKE_MS),
                Err(Error::ConnectionClosed | Error::AlreadyClosed) => {
                    self.closed.store(true, Ordering::Release);
                    return Received::Closed;
                }
                Err(_) => return if self.closed.load(Ordering::Acquire) { Received::Closed } else { Received::Failed },
            }
        }
    }

    pub fn send(&self, data: &[u8]) -> bool {
        if self.closed.load(Ordering::Acquire) {
            return false;
        }
        let mut ws = self.ws.lock().unwrap();
        let mut result = ws.send(Message::Binary(tungstenite::Bytes::copy_from_slice(data)));
        // A full kernel send buffer leaves the frame queued in tungstenite; finish writing it before returning.
        while matches!(&result, Err(e) if is_would_block(e)) {
            wait(self.fd, libc::POLLOUT, IDLE_WAKE_MS);
            result = ws.flush();
        }
        result.is_ok()
    }

    pub fn close(&self, code: u16) {
        if self.closed.swap(true, Ordering::AcqRel) {
            return;
        }
        self.close_code.store(code as i32, Ordering::Release);
        let mut ws = self.ws.lock().unwrap();
        let _ = ws.close(Some(CloseFrame { code: code.into(), reason: "".into() }));
        let _ = ws.flush();
        // Shutting the socket down wakes a receiver sleeping in poll(2).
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

/// One agent for the process: its pool keeps TLS connections to discord.com alive between requests,
/// so a REST call costs a round trip instead of a TCP + TLS handshake.
fn agent() -> &'static ureq::Agent {
    static AGENT: OnceLock<ureq::Agent> = OnceLock::new();
    AGENT.get_or_init(|| {
        ureq::Agent::config_builder()
            .http_status_as_error(false)
            .max_idle_connections(32)
            .max_idle_connections_per_host(16)
            .max_idle_age(Duration::from_secs(90))
            .timeout_connect(Some(CONNECT_TIMEOUT))
            .build()
            .into()
    })
}

/// `headers` is `Name: value` lines. Redirects are followed and gzip is decoded; non-2xx statuses are returned, not raised.
pub fn http(method: &str, url: &str, headers: &str, body: &[u8], timeout: Duration) -> Result<HttpResponse, HttpFailure> {
    let agent = agent();
    let mut request = ureq::http::Request::builder().method(method).uri(url);
    for line in headers.lines() {
        let Some((name, value)) = line.split_once(':') else { continue };
        // The client negotiates gzip itself, so a caller's Accept-Encoding must not ask for formats it cannot decode.
        if !name.eq_ignore_ascii_case("accept-encoding") {
            request = request.header(name.trim(), value.trim());
        }
    }
    let request = request.body(body).map_err(|_| HttpFailure::Invalid)?;
    let request = agent.configure_request(request).timeout_global(Some(timeout)).build();
    let response = agent.run(request).map_err(|e| match e {
        ureq::Error::Timeout(_) => HttpFailure::TimedOut,
        ureq::Error::BadUri(_) | ureq::Error::Http(_) | ureq::Error::InvalidProxyUrl => HttpFailure::Invalid,
        _ => HttpFailure::Connection,
    })?;
    let status = response.status().as_u16();
    let mut headers = String::with_capacity(1024);
    for (name, value) in response.headers() {
        if let Ok(value) = value.to_str() {
            headers.push_str(name.as_str());
            headers.push_str(": ");
            headers.push_str(value);
            headers.push('\n');
        }
    }
    let expected = response.body().content_length().unwrap_or(0) as usize;
    let mut body = Vec::with_capacity(expected.min(64 * 1024 * 1024));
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
