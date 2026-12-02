//! Questions to servers that sign their answers: time stamps, OCSP and revocation lists. It only
//! runs after the person agreed to the connection for that run.
//!
//! Plain `http` is allowed here, unlike for downloads: these services are published over `http`
//! on purpose (a secure connection would need a certificate check that itself needs revocation
//! data), and every answer is signed and checked by the engine.

use application::AppError;
use application::signing::WebClient;
use domain::ErrorCode;
use std::net::{IpAddr, ToSocketAddrs};
use std::time::Duration;
use ureq::config::Config;
use ureq::tls::{TlsConfig, TlsProvider};

/// Longest a whole request may take.
const TOTAL_TIMEOUT: Duration = Duration::from_secs(60);
/// Longest the server may stay silent.
const IDLE_TIMEOUT: Duration = Duration::from_secs(20);

/// [`WebClient`] over `ureq` and the Windows TLS stack.
#[derive(Debug, Clone)]
pub struct HttpWeb {
    agent: ureq::Agent,
    #[cfg(any(test, feature = "test-loopback"))]
    allow_loopback: bool,
}

impl Default for HttpWeb {
    fn default() -> Self {
        Self::new()
    }
}

impl HttpWeb {
    /// Creates a client that blocks redirects and non-public (SSRF) destinations.
    pub fn new() -> Self {
        let config = Config::builder()
            .https_only(false)
            .max_redirects(0)
            .http_status_as_error(true)
            .timeout_global(Some(TOTAL_TIMEOUT))
            .timeout_recv_response(Some(IDLE_TIMEOUT))
            .tls_config(
                TlsConfig::builder()
                    .provider(TlsProvider::NativeTls)
                    .build(),
            )
            .build();
        Self {
            agent: config.into(),
            #[cfg(any(test, feature = "test-loopback"))]
            allow_loopback: false,
        }
    }

    /// Creates a client that permits `127.0.0.1` / `localhost` targets for local test servers
    /// while still blocking private networks, link-local metadata, and HTTP redirects.
    #[cfg(any(test, feature = "test-loopback"))]
    pub fn with_loopback_for_test() -> Self {
        let mut client = Self::new();
        client.allow_loopback = true;
        client
    }

    fn allows_loopback(&self) -> bool {
        #[cfg(any(test, feature = "test-loopback"))]
        {
            self.allow_loopback
        }
        #[cfg(not(any(test, feature = "test-loopback")))]
        {
            false
        }
    }
}

fn unavailable(what: &str, why: &str) -> AppError {
    AppError::new(
        ErrorCode::NetworkUnavailable,
        format!(
            "The request to the {what} did not work ({why}). Check your internet connection, or sign at a lower level that needs no server."
        ),
    )
}

fn parse_authority(authority: &str, default_port: u16) -> Option<(&str, u16)> {
    if let Some(rest) = authority.strip_prefix('[') {
        let end = rest.find(']')?;
        let host = &rest[..end];
        let after = &rest[end + 1..];
        if after.is_empty() {
            return (!host.is_empty()).then_some((host, default_port));
        }
        let port = after.strip_prefix(':')?.parse::<u16>().ok()?;
        return (!host.is_empty()).then_some((host, port));
    }
    if let Some((host, port_str)) = authority.rsplit_once(':')
        && !host.contains(':')
    {
        let port = port_str.parse::<u16>().ok()?;
        return (!host.is_empty()).then_some((host, port));
    }
    (!authority.is_empty() && !authority.contains(':')).then_some((authority, default_port))
}

fn is_forbidden_ip(ip: IpAddr, allow_loopback: bool) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            if allow_loopback && v4.is_loopback() {
                return false;
            }
            let o = v4.octets();
            v4.is_loopback()
                || v4.is_private()
                || v4.is_link_local()
                || v4.is_unspecified()
                || v4.is_broadcast()
                || v4.is_multicast()
                || o[0] == 0
                || (o[0] == 100 && (64..=127).contains(&o[1]))
                || (o[0] == 192 && o[1] == 0 && (o[2] == 0 || o[2] == 2))
                || (o[0] == 198 && (o[1] == 18 || o[1] == 19))
                || (o[0] == 198 && o[1] == 51 && o[2] == 100)
                || (o[0] == 203 && o[1] == 0 && o[2] == 113)
                || o[0] >= 240
        }
        IpAddr::V6(v6) => {
            if let Some(mapped) = v6.to_ipv4_mapped() {
                return is_forbidden_ip(IpAddr::V4(mapped), allow_loopback);
            }
            if allow_loopback && v6.is_loopback() {
                return false;
            }
            let s = v6.segments();
            v6.is_loopback()
                || v6.is_unspecified()
                || v6.is_multicast()
                || (s[0] & 0xfe00) == 0xfc00
                || (s[0] & 0xffc0) == 0xfe80
        }
    }
}

fn check_address(url: &str, allow_loopback: bool) -> Result<(), AppError> {
    let lower = url.to_ascii_lowercase();
    let (default_port, rest) = if lower.starts_with("http://") {
        (80u16, url.get(7..).unwrap_or(""))
    } else if lower.starts_with("https://") {
        (443u16, url.get(8..).unwrap_or(""))
    } else {
        return Err(unavailable(
            "server",
            "only http and https addresses are used",
        ));
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    if authority.is_empty() || authority.contains('@') {
        return Err(unavailable("server", "the server address is not valid"));
    }
    let (host, port) = parse_authority(authority, default_port)
        .ok_or_else(|| unavailable("server", "the server address is not valid"))?;
    let host_lower = host.to_ascii_lowercase();
    if (!allow_loopback && (host_lower == "localhost" || host_lower.ends_with(".localhost")))
        || host_lower.ends_with(".local")
    {
        return Err(unavailable("server", "local network addresses are blocked"));
    }
    if let Ok(ip) = host.parse::<IpAddr>() {
        if is_forbidden_ip(ip, allow_loopback) {
            return Err(unavailable(
                "server",
                "private or loopback addresses are blocked",
            ));
        }
        return Ok(());
    }
    if let Ok(addrs) = (host, port).to_socket_addrs() {
        for addr in addrs {
            if is_forbidden_ip(addr.ip(), allow_loopback) {
                return Err(unavailable(
                    "server",
                    "private or loopback addresses are blocked",
                ));
            }
        }
    }
    Ok(())
}

fn reason(error: &ureq::Error) -> String {
    match error {
        ureq::Error::StatusCode(code) => format!("the server answered {code}"),
        ureq::Error::Timeout(_) => "the server took too long".to_owned(),
        _ => "the server could not be reached".to_owned(),
    }
}

fn read_response(
    mut response: ureq::http::Response<ureq::Body>,
    max_bytes: u64,
) -> Result<Vec<u8>, AppError> {
    let status = response.status().as_u16();
    if status >= 300 {
        return Err(unavailable(
            "server",
            &format!("the server answered {status}"),
        ));
    }
    response
        .body_mut()
        .with_config()
        .limit(max_bytes)
        .read_to_vec()
        .map_err(|_| unavailable("server", "the answer is too large or broke off"))
}

impl WebClient for HttpWeb {
    fn get(&self, url: &str, max_bytes: u64) -> Result<Vec<u8>, AppError> {
        check_address(url, self.allows_loopback())?;
        let response = self
            .agent
            .get(url)
            .call()
            .map_err(|e| unavailable("server", &reason(&e)))?;
        read_response(response, max_bytes)
    }

    fn post(
        &self,
        url: &str,
        content_type: &str,
        body: &[u8],
        max_bytes: u64,
    ) -> Result<Vec<u8>, AppError> {
        check_address(url, self.allows_loopback())?;
        let response = self
            .agent
            .post(url)
            .content_type(content_type)
            .send(body)
            .map_err(|e| unavailable("server", &reason(&e)))?;
        read_response(response, max_bytes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::net::TcpListener;

    /// A one-shot server that answers every request with `answer` and sends the request bytes
    /// back through the channel.
    fn serve(answer: &'static [u8]) -> (String, std::sync::mpsc::Receiver<Vec<u8>>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/x", listener.local_addr().unwrap());
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buf = vec![0u8; 8192];
                let mut got = Vec::new();
                stream
                    .set_read_timeout(Some(Duration::from_millis(500)))
                    .ok();
                // Read the headers, then as much body as they announce.
                loop {
                    let text = String::from_utf8_lossy(&got).to_lowercase();
                    if let Some(end) = text.find(
                        "

",
                    ) {
                        let wanted: usize = text
                            .lines()
                            .find_map(|l| l.strip_prefix("content-length:"))
                            .and_then(|v| v.trim().parse().ok())
                            .unwrap_or(0);
                        if got.len() >= end + 4 + wanted {
                            break;
                        }
                    }
                    match stream.read(&mut buf) {
                        Ok(0) | Err(_) => break,
                        Ok(n) => got.extend_from_slice(&buf[..n]),
                    }
                }
                let head = format!(
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    answer.len()
                );
                stream.write_all(head.as_bytes()).ok();
                stream.write_all(answer).ok();
                tx.send(got).ok();
            }
        });
        (url, rx)
    }

    #[test]
    fn a_get_returns_the_body() {
        let (url, _rx) = serve(b"hello");
        assert_eq!(
            HttpWeb::with_loopback_for_test().get(&url, 100).unwrap(),
            b"hello"
        );
    }

    #[test]
    fn a_post_sends_the_body_with_its_content_type() {
        let (url, rx) = serve(b"answer");
        let got = HttpWeb::with_loopback_for_test()
            .post(&url, "application/timestamp-query", b"QUESTION", 100)
            .unwrap();
        assert_eq!(got, b"answer");
        let request = String::from_utf8_lossy(&rx.recv().unwrap()).to_lowercase();
        assert!(request.starts_with("post /x"), "{request}");
        assert!(
            request.contains("content-type: application/timestamp-query"),
            "{request}"
        );
        assert!(
            request.contains("question") || request.contains("QUESTION"),
            "{request}"
        );
    }

    #[test]
    fn an_answer_larger_than_the_limit_is_refused() {
        let (url, _rx) = serve(b"0123456789");
        let err = HttpWeb::with_loopback_for_test().get(&url, 4).unwrap_err();
        assert_eq!(err.code, ErrorCode::NetworkUnavailable);
    }

    #[test]
    fn other_schemes_are_not_used() {
        for url in ["ftp://x/y", "file:///etc/passwd", "gopher://x"] {
            assert_eq!(
                HttpWeb::new().get(url, 10).unwrap_err().code,
                ErrorCode::NetworkUnavailable,
                "{url}"
            );
        }
    }

    #[test]
    fn an_unreachable_server_is_a_clear_error() {
        let err = HttpWeb::new()
            .get("http://127.0.0.1:9/none", 10)
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::NetworkUnavailable);
        assert!(err.message.contains("internet"), "{}", err.message);
    }

    #[test]
    fn regression_web_blocks_private_and_metadata_ssrf() {
        let web = HttpWeb::new();
        for url in [
            "http://127.0.0.1:11434/api/tags",
            "http://localhost:8080/v1/models",
            "http://169.254.169.254/latest/meta-data/",
            "http://10.0.0.1/ocsp",
            "http://172.16.0.1/crl",
            "http://192.168.1.1/tsa",
            "http://[::1]:8080/ocsp",
            "http://[::ffff:127.0.0.1]/ocsp",
            "http://[fe80::1]/ocsp",
            "http://user:pass@example.invalid/ocsp",
        ] {
            let err = web.get(url, 1024).unwrap_err();
            assert_eq!(err.code, ErrorCode::NetworkUnavailable, "{url}");
        }
    }

    #[test]
    fn regression_web_rejects_redirects() {
        let target = TcpListener::bind("127.0.0.1:0").unwrap();
        let target_addr = target.local_addr().unwrap();
        let hits = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let hits_bg = hits.clone();
        std::thread::spawn(move || {
            if let Ok((_s, _)) = target.accept() {
                hits_bg.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            }
        });

        let redirector = TcpListener::bind("127.0.0.1:0").unwrap();
        let redir_url = format!("http://{}/start", redirector.local_addr().unwrap());
        std::thread::spawn(move || {
            if let Ok((mut s, _)) = redirector.accept() {
                let mut buf = [0u8; 1024];
                let _ = s.read(&mut buf);
                let resp = format!(
                    "HTTP/1.1 302 Found\r\nLocation: http://{target_addr}/secret\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                );
                let _ = s.write_all(resp.as_bytes());
            }
        });

        let err = HttpWeb::with_loopback_for_test()
            .get(&redir_url, 1024)
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::NetworkUnavailable);
        assert_eq!(hits.load(std::sync::atomic::Ordering::SeqCst), 0);
    }
}
