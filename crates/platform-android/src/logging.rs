//! Structured local JSON logging with 14-day retention and zero PII/document leakage.

use application::AppError;
use application::ports::{LogLevel, Logger};
use sha2::{Digest, Sha256};
use std::path::Path;
use tracing_appender::non_blocking::WorkerGuard;
use tracing_appender::rolling::{RollingFileAppender, Rotation};

/// Daily log retention window.
pub const LOG_RETENTION_DAYS: usize = 14;

/// Short non-reversible path hash for logs.
pub fn hash_path(path: &Path) -> String {
    let digest = Sha256::digest(path.to_string_lossy().to_lowercase().as_bytes());
    digest.iter().take(6).map(|b| format!("{b:02x}")).collect()
}

/// Keeps background log writer alive until process shutdown.
pub struct LogGuard {
    _guard: WorkerGuard,
}

/// Initializes local JSON logging inside `logs_dir`.
pub fn init_logging(logs_dir: &Path) -> Result<LogGuard, AppError> {
    let appender = RollingFileAppender::builder()
        .rotation(Rotation::DAILY)
        .filename_prefix("quirewise")
        .filename_suffix("log")
        .max_log_files(LOG_RETENTION_DAYS)
        .build(logs_dir)
        .map_err(|_| AppError::internal("opening the log folder"))?;
    let (writer, guard) = tracing_appender::non_blocking(appender);
    let subscriber = tracing_subscriber::fmt()
        .json()
        .with_writer(writer)
        .with_ansi(false)
        .with_target(false)
        .finish();
    let _ = tracing::subscriber::set_global_default(subscriber);
    Ok(LogGuard { _guard: guard })
}

/// [`Logger`] adapter forwarding structured event tokens to `tracing`.
#[derive(Debug, Clone, Copy, Default)]
pub struct AndroidLogger;

impl Logger for AndroidLogger {
    fn log(&self, level: LogLevel, event: &str) {
        match level {
            LogLevel::Info => tracing::info!(event),
            LogLevel::Warn => tracing::warn!(event),
            LogLevel::Error => tracing::error!(event),
        }
    }
}
