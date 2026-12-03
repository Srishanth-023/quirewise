//! Optional virtual filesystem hook used by Android's `isolatedProcess` worker.
//!
//! When running inside `PdfWorkerService`, no filesystem directory is writable due to Android
//! SELinux `isolated_app` isolation. The worker installs a [`VirtualFsProvider`] over Binder FDs
//! and bounded in-memory buffers so `FileStore`, PDFium, and `lopdf` operate seamlessly without
//! touching disk. When no provider is installed (Windows Desktop, CLI, tests), every helper passes
//! directly through to `std::fs`.

use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Seek, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};

use domain::ErrorCode;

use crate::error::AppError;

/// Unified stream handle returned by [`open`], [`create`], and [`create_new`].
pub trait VirtualStream: Read + Write + Seek + Send {}

impl<T: Read + Write + Seek + Send> VirtualStream for T {}

/// Platform hook servicing virtual paths (for example `/__qw_isolated__/...`).
pub trait VirtualFsProvider: Send + Sync {
    /// Returns `true` when `path` belongs to this virtual namespace.
    fn handles(&self, path: &Path) -> bool;

    /// Returns a normalized path for virtual inputs without dereferencing host directories.
    fn canonicalize(&self, path: &Path) -> io::Result<PathBuf>;

    /// Returns whether a virtual path currently exists.
    fn exists(&self, path: &Path) -> bool;

    /// Returns byte length of a virtual file.
    fn len(&self, path: &Path) -> io::Result<u64>;

    /// Reads up to `max` leading bytes from `path`.
    fn read_head(&self, path: &Path, max: usize) -> io::Result<Vec<u8>>;

    /// Opens an existing virtual file for reading and seeking.
    fn open_read(&self, path: &Path) -> io::Result<Box<dyn VirtualStream>>;

    /// Creates or truncates a writable virtual file.
    fn create_truncate(&self, path: &Path) -> io::Result<Box<dyn VirtualStream>>;

    /// Atomically creates a brand-new virtual file, failing with `AlreadyExists` if present.
    fn create_new(&self, path: &Path) -> io::Result<Box<dyn VirtualStream>>;

    /// Copies bytes between two virtual paths.
    fn copy_file(&self, from: &Path, to: &Path) -> io::Result<()>;

    /// Renames `from` to `to` without overwriting an existing destination.
    fn rename(&self, from: &Path, to: &Path) -> io::Result<()>;

    /// Removes a virtual path if present.
    fn remove_file(&self, path: &Path);
}

static PROVIDER: OnceLock<Arc<dyn VirtualFsProvider>> = OnceLock::new();

/// Installs the process-wide virtual FS provider (idempotent if already installed).
pub fn install_provider(provider: Arc<dyn VirtualFsProvider>) -> Result<(), AppError> {
    if PROVIDER.set(provider).is_err() {
        return Err(AppError::new(
            ErrorCode::Internal,
            "Virtual filesystem provider was already initialized.",
        ));
    }
    Ok(())
}

fn provider_for(path: &Path) -> Option<&'static Arc<dyn VirtualFsProvider>> {
    PROVIDER.get().filter(|p| p.handles(path))
}

/// Returns `true` when `path` is owned by an active [`VirtualFsProvider`].
pub fn is_virtual(path: &Path) -> bool {
    provider_for(path).is_some()
}

/// Canonicalizes `path` via VFS when handled, else `std::fs::canonicalize`.
pub fn canonicalize(path: &Path) -> io::Result<PathBuf> {
    if let Some(p) = provider_for(path) {
        p.canonicalize(path)
    } else {
        fs::canonicalize(path)
    }
}

/// Checks whether `path` exists.
pub fn exists(path: &Path) -> bool {
    if let Some(p) = provider_for(path) {
        p.exists(path)
    } else {
        path.exists()
    }
}

/// Returns file byte length of `path`.
pub fn len(path: &Path) -> io::Result<u64> {
    if let Some(p) = provider_for(path) {
        p.len(path)
    } else {
        fs::metadata(path).map(|m| m.len())
    }
}

/// Reads up to `max` leading bytes from `path`.
pub fn read_head(path: &Path, max: usize) -> io::Result<Vec<u8>> {
    if let Some(p) = provider_for(path) {
        return p.read_head(path, max);
    }
    let file = File::open(path)?;
    let mut head = Vec::new();
    file.take(max as u64).read_to_end(&mut head)?;
    Ok(head)
}

/// Opens `path` for reading.
pub fn open(path: &Path) -> io::Result<Box<dyn VirtualStream>> {
    if let Some(p) = provider_for(path) {
        p.open_read(path)
    } else {
        Ok(Box::new(File::open(path)?))
    }
}

/// Creates or truncates `path` for writing.
pub fn create(path: &Path) -> io::Result<Box<dyn VirtualStream>> {
    if let Some(p) = provider_for(path) {
        p.create_truncate(path)
    } else {
        Ok(Box::new(File::create(path)?))
    }
}

/// Atomically creates `path` for read/write, failing if it already exists.
pub fn create_new(path: &Path) -> io::Result<Box<dyn VirtualStream>> {
    if let Some(p) = provider_for(path) {
        p.create_new(path)
    } else {
        Ok(Box::new(
            OpenOptions::new()
                .read(true)
                .write(true)
                .create_new(true)
                .open(path)?,
        ))
    }
}

/// Removes a file, ignoring missing paths.
pub fn remove_file(path: &Path) {
    if let Some(p) = provider_for(path) {
        p.remove_file(path);
    } else {
        let _ = fs::remove_file(path);
    }
}

/// Copies bytes from `from` to `to`.
pub fn copy_file(from: &Path, to: &Path) -> io::Result<()> {
    match (provider_for(from), provider_for(to)) {
        (Some(pf), Some(_pt)) => pf.copy_file(from, to),
        (None, None) => fs::copy(from, to).map(|_| ()),
        _ => {
            let mut src = open(from)?;
            let mut dst = create(to)?;
            io::copy(&mut src, &mut dst)?;
            dst.flush()
        }
    }
}

/// Reads an entire file into bytes through VFS or `std::fs`.
pub fn read_all(path: &Path) -> io::Result<Vec<u8>> {
    if provider_for(path).is_some() {
        let mut r = open(path)?;
        let mut out = Vec::new();
        r.read_to_end(&mut out)?;
        Ok(out)
    } else {
        fs::read(path)
    }
}

/// Alias for [`read_all`], matching `std::fs::read`.
pub fn read(path: &Path) -> io::Result<Vec<u8>> {
    read_all(path)
}

/// Writes `bytes` completely through VFS or `std::fs`.
pub fn write(path: &Path, bytes: &[u8]) -> io::Result<()> {
    if provider_for(path).is_some() {
        let mut w = create(path)?;
        w.write_all(bytes)?;
        w.flush()
    } else {
        fs::write(path, bytes)
    }
}

/// Renames `from` to `to` if both live in the same VFS or host FS.
pub fn rename(from: &Path, to: &Path) -> io::Result<()> {
    match (provider_for(from), provider_for(to)) {
        (Some(pf), Some(_pt)) => pf.rename(from, to),
        (None, None) => fs::rename(from, to),
        _ => Err(io::Error::new(
            io::ErrorKind::CrossesDevices,
            "cannot rename across virtual and host filesystems",
        )),
    }
}
