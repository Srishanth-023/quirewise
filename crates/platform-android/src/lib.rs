//! Android infrastructure adapters implementing `quirewise-application` ports.
//!
//! Keeps Android sandbox storage, Keystore-sealed secrets, atomic non-overwriting file writes,
//! structured logging, and offline-first policies decoupled from JNI/Binder FFI mechanics in
//! `quirewise-mobile-bridge`.
#![forbid(unsafe_code)]
#![cfg_attr(test, allow(clippy::unwrap_used, clippy::expect_used, clippy::panic))]

pub mod clock;
pub mod components;
pub mod file_store;
pub mod logging;
pub mod paths;
pub mod recent;
pub mod recipes;
pub mod settings;
pub mod signatures;
pub mod vault;
pub mod web;

pub use clock::AndroidClock;
pub use components::AndroidComponentStore;
pub use file_store::{AndroidFileStore, copy_unique_to_dir, replace_own_file};
pub use logging::{AndroidLogger, LogGuard, hash_path, init_logging};
pub use paths::AndroidPaths;
pub use recent::{AndroidRecentStore, AndroidUnixClock};
pub use recipes::AndroidRecipeStore;
pub use settings::AndroidSettingsStore;
pub use signatures::AndroidSignatureStore;
pub use vault::{AndroidSecretVault, KeystoreBackend};
pub use web::{AndroidWebClient, WebBackend, validate_public_url};
