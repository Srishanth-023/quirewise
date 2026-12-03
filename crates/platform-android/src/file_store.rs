//! Atomic, non-overwriting file store for Android app sandbox storage.

use application::AppError;
use application::ports::FileStore;
use domain::ErrorCode;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

/// [`FileStore`] backed by Android sandbox filesystem operations.
#[derive(Debug, Clone, Copy, Default)]
pub struct AndroidFileStore;

struct TempGuard<'a> {
    path: &'a Path,
    armed: bool,
}

impl Drop for TempGuard<'_> {
    fn drop(&mut self) {
        if self.armed {
            let _ = fs::remove_file(self.path);
        }
    }
}

fn temp_name(dest: &Path) -> String {
    let stem = dest
        .file_stem()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default();
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    format!(".{stem}.{}.{nanos}.qwtmp", std::process::id())
}

impl FileStore for AndroidFileStore {
    fn canonicalize(&self, path: &Path) -> Result<PathBuf, AppError> {
        application::vfs::canonicalize(path).map_err(|e| AppError::from_io("open the file", &e))
    }

    fn exists(&self, path: &Path) -> bool {
        application::vfs::exists(path)
    }

    fn len(&self, path: &Path) -> Result<u64, AppError> {
        application::vfs::len(path).map_err(|e| AppError::from_io("read the file size", &e))
    }

    fn read_head(&self, path: &Path, max: usize) -> Result<Vec<u8>, AppError> {
        application::vfs::read_head(path, max).map_err(|e| AppError::from_io("read the file", &e))
    }

    fn remove_file(&self, path: &Path) {
        application::vfs::remove_file(path);
    }

    fn copy_file(&self, from: &Path, to: &Path) -> Result<(), AppError> {
        application::vfs::copy_file(from, to).map_err(|e| AppError::from_io("copy the file", &e))
    }

    fn modified_unix(&self, path: &Path) -> Option<u64> {
        if application::vfs::is_virtual(path) {
            return None;
        }
        fs::metadata(path)
            .ok()?
            .modified()
            .ok()?
            .duration_since(UNIX_EPOCH)
            .ok()
            .map(|d| d.as_secs())
    }

    fn publish(
        &self,
        dest: &Path,
        produce: &mut dyn FnMut(&Path) -> Result<(), AppError>,
        verify: &dyn Fn(&Path) -> Result<(), AppError>,
    ) -> Result<PathBuf, AppError> {
        let denied = || {
            AppError::new(
                ErrorCode::PathDenied,
                "An output file with this name already exists. Quirewise never overwrites files; run again to get a new name.",
            )
        };
        if application::vfs::exists(dest) {
            return Err(denied());
        }
        let dir = dest
            .parent()
            .filter(|d| !d.as_os_str().is_empty())
            .ok_or_else(|| AppError::internal("choosing the output folder"))?;
        if !application::vfs::is_virtual(dest) {
            fs::create_dir_all(dir)
                .map_err(|e| AppError::from_io("create the output folder", &e))?;
        }
        let temp = dir.join(temp_name(dest));
        let mut guard = TempGuard {
            path: &temp,
            armed: true,
        };

        produce(&temp)?;
        if !application::vfs::is_virtual(dest) {
            OpenOptions::new()
                .write(true)
                .open(&temp)
                .and_then(|f| f.sync_all())
                .map_err(|e| AppError::from_io("save the output", &e))?;
        }

        verify(&temp)?;

        if application::vfs::is_virtual(dest) {
            if application::vfs::exists(dest) {
                return Err(denied());
            }
            application::vfs::rename(&temp, dest)
                .map_err(|e| AppError::from_io("save the output", &e))?;
            guard.armed = false;
            return Ok(dest.to_path_buf());
        }

        match fs::hard_link(&temp, dest) {
            Ok(()) => {}
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => return Err(denied()),
            Err(_) => {
                if dest.exists() {
                    return Err(denied());
                }
                fs::rename(&temp, dest).map_err(|e| AppError::from_io("save the output", &e))?;
                guard.armed = false;
                return Ok(dest.to_path_buf());
            }
        }
        Ok(dest.to_path_buf())
    }

    fn write_atomic(
        &self,
        dest: &Path,
        write: &mut dyn FnMut(&mut dyn Write) -> io::Result<()>,
        verify: &dyn Fn(&Path) -> Result<(), AppError>,
    ) -> Result<PathBuf, AppError> {
        self.publish(
            dest,
            &mut |temp| {
                let mut writer = application::vfs::create_new(temp)
                    .map_err(|e| AppError::from_io("create the output file", &e))?;
                write(&mut writer).map_err(|e| AppError::from_io("write the output", &e))?;
                writer
                    .flush()
                    .map_err(|e| AppError::from_io("write the output", &e))
            },
            verify,
        )
    }
}

/// Replaces a file owned by Quirewise itself (settings, recipes, recents) atomically.
///
/// Never use this for user output documents.
pub fn replace_own_file(dest: &Path, bytes: &[u8]) -> Result<(), AppError> {
    let dir = dest
        .parent()
        .filter(|d| !d.as_os_str().is_empty())
        .ok_or_else(|| AppError::internal("saving settings"))?;
    fs::create_dir_all(dir).map_err(|e| AppError::from_io("create the settings folder", &e))?;
    let temp = dir.join(temp_name(dest));
    let mut guard = TempGuard {
        path: &temp,
        armed: true,
    };
    let mut file = File::create(&temp).map_err(|e| AppError::from_io("save the file", &e))?;
    file.write_all(bytes)
        .and_then(|()| file.sync_all())
        .map_err(|e| AppError::from_io("save the file", &e))?;
    drop(file);
    fs::rename(&temp, dest).map_err(|e| AppError::from_io("save the file", &e))?;
    guard.armed = false;
    Ok(())
}

/// Copies `source` into `dir` without overwriting existing files, choosing a unique name.
pub fn copy_unique_to_dir(dir: &Path, source: &Path) -> Result<PathBuf, AppError> {
    let expected_len = AndroidFileStore.len(source)?;
    let raw_stem = source
        .file_stem()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default();
    let stem = domain::naming::sanitize_stem(&raw_stem);
    let ext = source
        .extension()
        .map(|e| e.to_string_lossy().into_owned())
        .unwrap_or_default();
    let file_name =
        domain::naming::resolve_collision(&stem, &ext, |candidate| dir.join(candidate).exists())?;
    let dest = dir.join(file_name);
    AndroidFileStore.publish(
        &dest,
        &mut |tmp| AndroidFileStore.copy_file(source, tmp),
        &|tmp| {
            let actual_len = AndroidFileStore.len(tmp)?;
            if actual_len != expected_len {
                return Err(AppError::new(
                    ErrorCode::OutputVerifyFailed,
                    "The copied file did not match the expected size.",
                ));
            }
            Ok(())
        },
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn publish_never_overwrites_existing_files_and_cleans_failed_temp() {
        let dir = tempdir().unwrap();
        let target = dir.path().join("out.pdf");
        fs::write(&target, b"original").unwrap();

        let err = AndroidFileStore
            .write_atomic(&target, &mut |w| w.write_all(b"new"), &|_| Ok(()))
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::PathDenied);
        assert_eq!(fs::read(&target).unwrap(), b"original");

        let fresh = dir.path().join("fresh.pdf");
        let verify_err = AndroidFileStore
            .write_atomic(&fresh, &mut |w| w.write_all(b"bad"), &|_| {
                Err(AppError::new(ErrorCode::OutputVerifyFailed, "bad pdf"))
            })
            .unwrap_err();
        assert_eq!(verify_err.code, ErrorCode::OutputVerifyFailed);
        assert!(!fresh.exists());
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
    }

    #[test]
    fn copy_unique_picks_collision_free_name() {
        let dir = tempdir().unwrap();
        let out_dir = dir.path().join("out");
        let src = dir.path().join("doc.pdf");
        fs::write(&src, b"%PDF-1.7 test").unwrap();
        let first = copy_unique_to_dir(&out_dir, &src).unwrap();
        let second = copy_unique_to_dir(&out_dir, &src).unwrap();
        assert_ne!(first, second);
        assert_eq!(fs::read(first).unwrap(), fs::read(second).unwrap());
    }
}
