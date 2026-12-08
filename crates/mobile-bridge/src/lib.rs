//! Shared Rust bridge and isolated-worker runtime for Quirewise Android.
//!
//! Exposes pure metadata, validation, settings, recent-files, and recipe APIs to Flutter via
//! `flutter_rust_bridge` in the main app process, while keeping all untrusted PDF parsing and
//! execution isolated in `worker_runtime` / `jni_worker` (inside Android `isolatedProcess`).
#![deny(unsafe_code)]
#![cfg_attr(test, allow(clippy::unwrap_used, clippy::expect_used, clippy::panic))]

pub mod api;
pub mod availability;
mod ocr_android;
pub mod services;
pub mod verifier;
pub mod vfs_isolated;
pub mod worker_runtime;

#[cfg(target_os = "android")]
mod jni_worker;

#[allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::todo,
    missing_docs,
    dead_code,
    unused_imports,
    unsafe_code
)]
mod frb_generated;

pub use availability::{AndroidAvailabilityKind, ToolAvailability, describe_all_tools};
pub use services::{MobileServices, build_mobile_registry_only, build_mobile_worker_services};
pub use verifier::MobileVerifier;
pub use worker_runtime::WorkerRuntime;
