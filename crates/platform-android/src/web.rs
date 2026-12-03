//! Offline-first web client port (`WebClient`) with SSRF validation for user-consented
//! TSA/CRL/OCSP checks.

use application::AppError;
use application::signing::WebClient;
use domain::ErrorCode;
use std::net::IpAddr;
use std::sync::Arc;

/// Optional Kotlin/Android `HttpsURLConnection` delegate for user-consented signature checks.
pub trait WebBackend: Send + Sync {
    /// HTTP GET returning up to `max_bytes`.
    fn get(&self, url: &str, max_bytes: u64) -> Result<Vec<u8>, AppError>;
    /// HTTP POST returning up to `max_bytes`.
    fn post(
        &self,
        url: &str,
        content_type: &str,
        body: &[u8],
        max_bytes: u64,
    ) -> Result<Vec<u8>, AppError>;
}

/// Validates that `raw` is an `http`/`https` URL targeting a public non-loopback host.
pub fn validate_public_url(raw: &str) -> Result<(), AppError> {
    let trimmed = raw.trim();
    let rest = trimmed
        .strip_prefix("https://")
        .or_else(|| trimmed.strip_prefix("http://"))
        .ok_or_else(|| {
            AppError::new(
                ErrorCode::OptionInvalid,
                "Only HTTP and HTTPS web addresses are supported.",
            )
        })?;
    let host_port = rest.split(['/', '?', '#']).next().unwrap_or("");
    let host = if host_port.starts_with('[') {
        host_port
            .trim_start_matches('[')
            .split(']')
            .next()
            .unwrap_or("")
    } else {
        host_port.split(':').next().unwrap_or("")
    };
    if host.is_empty()
        || host.eq_ignore_ascii_case("localhost")
        || host.ends_with(".local")
        || host.ends_with(".internal")
    {
        return Err(AppError::new(
            ErrorCode::PathDenied,
            "Addresses pointing to local or private network hosts are not allowed.",
        ));
    }
    if let Ok(ip) = host.parse::<IpAddr>()
        && !is_public_ip(ip)
    {
        return Err(AppError::new(
            ErrorCode::PathDenied,
            "Addresses pointing to private or local network ranges are not allowed.",
        ));
    }
    Ok(())
}

fn is_public_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            !(v4.is_private()
                || v4.is_loopback()
                || v4.is_link_local()
                || v4.is_broadcast()
                || v4.is_documentation()
                || v4.is_unspecified()
                || (v4.octets()[0] == 100 && (v4.octets()[1] & 0xC0) == 0x40))
        }
        IpAddr::V6(v6) => {
            !(v6.is_loopback()
                || v6.is_unspecified()
                || v6.is_unique_local()
                || v6.is_unicast_link_local()
                || v6
                    .to_ipv4_mapped()
                    .is_some_and(|v4| !is_public_ip(IpAddr::V4(v4))))
        }
    }
}

/// [`WebClient`] enforcing offline-by-default operation unless a backend is attached and URL
/// validation passes.
#[derive(Clone, Default)]
pub struct AndroidWebClient {
    backend: Option<Arc<dyn WebBackend>>,
}

impl AndroidWebClient {
    /// Offline client refusing all outbound network calls.
    pub fn offline() -> Self {
        Self { backend: None }
    }

    /// Client forwarding validated requests to `backend`.
    pub fn with_backend(backend: Arc<dyn WebBackend>) -> Self {
        Self {
            backend: Some(backend),
        }
    }
}

impl WebClient for AndroidWebClient {
    fn get(&self, url: &str, max_bytes: u64) -> Result<Vec<u8>, AppError> {
        validate_public_url(url)?;
        let Some(backend) = &self.backend else {
            return Err(AppError::new(
                ErrorCode::NetworkConsentRequired,
                "Offline mode is active. Allow network access to contact the server.",
            ));
        };
        backend.get(url, max_bytes)
    }

    fn post(
        &self,
        url: &str,
        content_type: &str,
        body: &[u8],
        max_bytes: u64,
    ) -> Result<Vec<u8>, AppError> {
        validate_public_url(url)?;
        let Some(backend) = &self.backend else {
            return Err(AppError::new(
                ErrorCode::NetworkConsentRequired,
                "Offline mode is active. Allow network access to contact the server.",
            ));
        };
        backend.post(url, content_type, body, max_bytes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_private_and_loopback_urls() {
        for bad in [
            "http://localhost/ocsp",
            "http://127.0.0.1:8080/tsa",
            "https://10.0.0.1/crl",
            "http://169.254.169.254/latest",
            "http://192.168.1.1/a",
            "https://[::1]/a",
            "file:///etc/passwd",
        ] {
            assert!(validate_public_url(bad).is_err(), "must reject {bad}");
        }
        assert!(validate_public_url("https://timestamp.example.org/tsa").is_ok());
    }
}
