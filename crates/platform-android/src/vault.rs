//! Hardware-backed secret sealing port for Android Keystore (`SecretVault`).

use application::AppError;
use application::ports::SecretVault;
use domain::ErrorCode;
use std::sync::Arc;

/// Platform backend invoked by [`AndroidSecretVault`], backed by Kotlin Android Keystore AES-GCM-256.
pub trait KeystoreBackend: Send + Sync {
    /// Encrypts `plain` using a hardware-backed Keystore key and prepends nonce/tag framing.
    fn seal(&self, plain: &[u8]) -> Result<Vec<u8>, AppError>;

    /// Decrypts `sealed` produced by [`Self::seal`].
    fn unseal(&self, sealed: &[u8]) -> Result<Vec<u8>, AppError>;
}

/// [`SecretVault`] delegating secret protection to Android Keystore.
#[derive(Clone, Default)]
pub struct AndroidSecretVault {
    backend: Option<Arc<dyn KeystoreBackend>>,
}

impl AndroidSecretVault {
    /// Creates an empty vault that returns [`ErrorCode::ComponentMissing`] until bound.
    pub fn unavailable() -> Self {
        Self { backend: None }
    }

    /// Creates a vault backed by `backend`.
    pub fn with_backend(backend: Arc<dyn KeystoreBackend>) -> Self {
        Self {
            backend: Some(backend),
        }
    }
}

impl SecretVault for AndroidSecretVault {
    fn protect(&self, plain: &[u8]) -> Result<Vec<u8>, AppError> {
        let Some(backend) = &self.backend else {
            return Err(AppError::new(
                ErrorCode::ComponentMissing,
                "Android Keystore vault is not initialized.",
            ));
        };
        backend.seal(plain)
    }

    fn unprotect(&self, sealed: &[u8]) -> Result<Vec<u8>, AppError> {
        let Some(backend) = &self.backend else {
            return Err(AppError::new(
                ErrorCode::ComponentMissing,
                "Android Keystore vault is not initialized.",
            ));
        };
        backend.unseal(sealed)
    }
}
