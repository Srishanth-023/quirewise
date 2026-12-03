//! Recent-files store and Unix clock for Android.

use application::AppError;
use application::recent::{RecentFile, RecentStore, UnixClock};
use std::fs;
use std::io;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::file_store::replace_own_file;

/// JSON-file store for recently opened PDFs inside the app sandbox.
#[derive(Debug, Clone)]
pub struct AndroidRecentStore {
    path: PathBuf,
}

impl AndroidRecentStore {
    /// Creates a store backed by `path`.
    pub fn new(path: PathBuf) -> Self {
        Self { path }
    }
}

impl RecentStore for AndroidRecentStore {
    fn load(&self) -> Result<Vec<RecentFile>, AppError> {
        match fs::read(&self.path) {
            Ok(bytes) => Ok(serde_json::from_slice(&bytes).unwrap_or_default()),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(Vec::new()),
            Err(e) => Err(AppError::from_io("read the recent files list", &e)),
        }
    }

    fn save(&self, files: &[RecentFile]) -> Result<(), AppError> {
        let bytes = serde_json::to_vec_pretty(files)
            .map_err(|_| AppError::internal("saving the recent files list"))?;
        replace_own_file(&self.path, &bytes)
    }
}

/// [`UnixClock`] backed by system clock.
#[derive(Debug, Clone, Copy, Default)]
pub struct AndroidUnixClock;

impl UnixClock for AndroidUnixClock {
    fn unix_seconds(&self) -> u64 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_secs())
    }
}
