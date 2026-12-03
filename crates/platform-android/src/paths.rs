//! Android sandbox directory layout (`filesDir`, `cacheDir`, `noBackupFilesDir`, `nativeLibraryDir`).

use application::AppError;
use std::fs;
use std::path::{Path, PathBuf};

/// Resolved Android application sandbox locations.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AndroidPaths {
    /// App-private persistent `settings.toml`.
    pub settings_file: PathBuf,
    /// Daily structured JSON logs (no PII or document content).
    pub logs_dir: PathBuf,
    /// Verified non-executable optional component bundles (AI models, tessdata).
    pub components_dir: PathBuf,
    /// Recent documents JSON store.
    pub recent_db: PathBuf,
    /// Saved workflow recipes JSON store.
    pub recipes_file: PathBuf,
    /// Sealed saved signatures (under `noBackupFilesDir` so cloud backup never syncs them).
    pub signatures_dir: PathBuf,
    /// Parent directory for ephemeral session scratch folders.
    pub temp_root: PathBuf,
    /// Staging folder for unexported output PDFs awaiting Save / Share.
    pub stage_dir: PathBuf,
    /// Ephemeral copies of SAF-picked input files.
    pub inputs_dir: PathBuf,
    /// Read-only `nativeLibraryDir` containing packaged `libpdfium.so`.
    pub native_lib_dir: PathBuf,
}

impl AndroidPaths {
    /// Builds paths from the standard Android `Context` directories.
    pub fn from_context_dirs(
        files_dir: impl Into<PathBuf>,
        cache_dir: impl Into<PathBuf>,
        no_backup_dir: impl Into<PathBuf>,
        native_lib_dir: impl Into<PathBuf>,
    ) -> Self {
        let files = files_dir.into();
        let cache = cache_dir.into();
        let no_backup = no_backup_dir.into();
        let native_lib = native_lib_dir.into();
        Self {
            settings_file: files.join("settings.toml"),
            logs_dir: no_backup.join("logs"),
            components_dir: files.join("components"),
            recent_db: files.join("recent.json"),
            recipes_file: files.join("recipes.json"),
            signatures_dir: no_backup.join("signatures"),
            temp_root: cache.join("temp"),
            stage_dir: cache.join("stage"),
            inputs_dir: cache.join("inputs"),
            native_lib_dir: native_lib,
        }
    }

    /// Creates a self-contained directory tree rooted at `root` for unit tests.
    pub fn for_test_root(root: &Path, native_lib_dir: impl Into<PathBuf>) -> Self {
        Self::from_context_dirs(
            root.join("files"),
            root.join("cache"),
            root.join("no_backup"),
            native_lib_dir,
        )
    }

    /// Ensures writable app directories exist.
    pub fn ensure_dirs(&self) -> Result<(), AppError> {
        for dir in [
            self.settings_file.parent().unwrap_or(&self.components_dir),
            &self.logs_dir,
            &self.components_dir,
            &self.signatures_dir,
            &self.temp_root,
            &self.stage_dir,
            &self.inputs_dir,
        ] {
            fs::create_dir_all(dir)
                .map_err(|e| AppError::from_io("create an application folder", &e))?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn context_dirs_place_sensitive_stores_outside_backup_tree() {
        let dir = tempdir().unwrap();
        let paths = AndroidPaths::for_test_root(dir.path(), dir.path().join("lib"));
        paths.ensure_dirs().unwrap();
        assert!(
            paths
                .signatures_dir
                .starts_with(dir.path().join("no_backup"))
        );
        assert!(paths.logs_dir.starts_with(dir.path().join("no_backup")));
        assert!(paths.stage_dir.starts_with(dir.path().join("cache")));
        assert!(paths.inputs_dir.is_dir());
    }
}
