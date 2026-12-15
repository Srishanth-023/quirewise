//! Safe in-process virtual filesystem provider for Android's `isolatedProcess` PDF worker.
//!
//! Backs `/__qw_isolated__/in/...` with position-independent `pread` readers over Binder
//! `ParcelFileDescriptor`s (zero RAM copy for large inputs) and `/__qw_isolated__/{tmp,out}/...`
//! with bounded in-memory streams. Completely `#![forbid(unsafe_code)]`.

use application::AppError;
use application::vfs::{VirtualFsProvider, VirtualStream, install_provider};
use std::collections::BTreeMap;
#[cfg(unix)]
use std::fs::File;
use std::io::{self, Cursor, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, OnceLock, RwLock};

#[cfg(unix)]
use std::os::unix::fs::FileExt;

/// Virtual filesystem root prefix intercepted inside the isolated worker process.
pub const VIRTUAL_ROOT: &str = "/__qw_isolated__";

const MAX_VIRTUAL_MEMORY_BYTES: u64 = 512 * 1024 * 1024;
static NEXT_SESSION: AtomicU64 = AtomicU64::new(1);
static INSTANCE: OnceLock<Arc<IsolatedVfs>> = OnceLock::new();

#[derive(Clone)]
enum Entry {
    Bytes(Arc<RwLock<Vec<u8>>>),
    #[cfg(unix)]
    ReadOnlyFd {
        file: Arc<File>,
        len: u64,
    },
}

impl Entry {
    fn byte_len(&self) -> u64 {
        match self {
            Self::Bytes(buf) => {
                let guard = buf.read().unwrap_or_else(|e| e.into_inner());
                guard.len() as u64
            }
            #[cfg(unix)]
            Self::ReadOnlyFd { len, .. } => *len,
        }
    }

    fn read_prefix(&self, max: usize) -> io::Result<Vec<u8>> {
        match self {
            Self::Bytes(buf) => {
                let guard = buf.read().unwrap_or_else(|e| e.into_inner());
                let take = guard.len().min(max);
                Ok(guard[..take].to_vec())
            }
            #[cfg(unix)]
            Self::ReadOnlyFd { file, len } => {
                let take = usize::try_from((*len).min(max as u64)).unwrap_or(0);
                let mut out = vec![0u8; take];
                let mut filled = 0usize;
                while filled < take {
                    let n = file.read_at(&mut out[filled..], filled as u64)?;
                    if n == 0 {
                        break;
                    }
                    filled += n;
                }
                out.truncate(filled);
                Ok(out)
            }
        }
    }
}

struct SharedBytesStream {
    buf: Arc<RwLock<Vec<u8>>>,
    cursor: Cursor<Vec<u8>>,
    writable: bool,
    total_budget: Arc<AtomicU64>,
    initial_len: usize,
}

impl SharedBytesStream {
    fn open_read(buf: Arc<RwLock<Vec<u8>>>, total_budget: Arc<AtomicU64>) -> Self {
        let snapshot = buf.read().unwrap_or_else(|e| e.into_inner()).clone();
        let initial_len = snapshot.len();
        Self {
            buf,
            cursor: Cursor::new(snapshot),
            writable: false,
            total_budget,
            initial_len,
        }
    }

    fn open_write(buf: Arc<RwLock<Vec<u8>>>, truncate: bool, total_budget: Arc<AtomicU64>) -> Self {
        let mut guard = buf.write().unwrap_or_else(|e| e.into_inner());
        let old_len = guard.len();
        if truncate {
            guard.clear();
            total_budget.fetch_sub(
                old_len.min(total_budget.load(Ordering::Relaxed) as usize) as u64,
                Ordering::Relaxed,
            );
        }
        let snapshot = guard.clone();
        let initial_len = snapshot.len();
        drop(guard);
        Self {
            buf,
            cursor: Cursor::new(snapshot),
            writable: true,
            total_budget,
            initial_len,
        }
    }

    fn commit(&mut self) -> io::Result<()> {
        if !self.writable {
            return Ok(());
        }
        let data = self.cursor.get_ref();
        let new_len = data.len();
        if new_len > self.initial_len {
            let delta = (new_len - self.initial_len) as u64;
            let prev = self.total_budget.fetch_add(delta, Ordering::Relaxed);
            if prev + delta > MAX_VIRTUAL_MEMORY_BYTES {
                self.total_budget.fetch_sub(delta, Ordering::Relaxed);
                return Err(io::Error::new(
                    io::ErrorKind::OutOfMemory,
                    "virtual worker scratch memory limit exceeded",
                ));
            }
        } else if self.initial_len > new_len {
            let delta = (self.initial_len - new_len) as u64;
            self.total_budget.fetch_sub(delta, Ordering::Relaxed);
        }
        let mut guard = self.buf.write().unwrap_or_else(|e| e.into_inner());
        *guard = data.clone();
        self.initial_len = new_len;
        Ok(())
    }
}

impl Drop for SharedBytesStream {
    fn drop(&mut self) {
        let _ = self.commit();
    }
}

impl Read for SharedBytesStream {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        self.cursor.read(out)
    }
}

impl Write for SharedBytesStream {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        if !self.writable {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "virtual file opened read-only",
            ));
        }
        self.cursor.write(bytes)
    }

    fn flush(&mut self) -> io::Result<()> {
        self.commit()
    }
}

impl Seek for SharedBytesStream {
    fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
        self.cursor.seek(pos)
    }
}

#[cfg(unix)]
struct PreadStream {
    file: Arc<File>,
    len: u64,
    pos: u64,
}

#[cfg(unix)]
impl Read for PreadStream {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        if self.pos >= self.len {
            return Ok(0);
        }
        let n = self.file.read_at(out, self.pos)?;
        self.pos = self.pos.saturating_add(n as u64);
        Ok(n)
    }
}

#[cfg(unix)]
impl Write for PreadStream {
    fn write(&mut self, _buf: &[u8]) -> io::Result<usize> {
        Err(io::Error::new(
            io::ErrorKind::PermissionDenied,
            "Binder input descriptor is read-only",
        ))
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

#[cfg(unix)]
impl Seek for PreadStream {
    fn seek(&mut self, style: SeekFrom) -> io::Result<u64> {
        let next = match style {
            SeekFrom::Start(offset) => offset as i128,
            SeekFrom::End(offset) => (self.len as i128).saturating_add(offset as i128),
            SeekFrom::Current(offset) => (self.pos as i128).saturating_add(offset as i128),
        };
        if next < 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid seek to a negative position",
            ));
        }
        self.pos = u64::try_from(next).unwrap_or(u64::MAX);
        Ok(self.pos)
    }
}

/// Process-wide virtual filesystem backing `/__qw_isolated__/...`.
pub struct IsolatedVfs {
    entries: RwLock<BTreeMap<PathBuf, Entry>>,
    budget: Arc<AtomicU64>,
}

impl Default for IsolatedVfs {
    fn default() -> Self {
        Self {
            entries: RwLock::new(BTreeMap::new()),
            budget: Arc::new(AtomicU64::new(0)),
        }
    }
}

fn normalize_virtual(path: &Path) -> io::Result<PathBuf> {
    let text = path.to_string_lossy().replace('\\', "/");
    if !text.starts_with(VIRTUAL_ROOT) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "not a virtual path",
        ));
    }
    let mut parts: Vec<&str> = Vec::new();
    for seg in text.split('/') {
        match seg {
            "" | "." => {}
            ".." => {
                if parts.len() <= 1 {
                    return Err(io::Error::new(
                        io::ErrorKind::PermissionDenied,
                        "path escapes virtual worker root",
                    ));
                }
                parts.pop();
            }
            s => parts.push(s),
        }
    }
    Ok(PathBuf::from(format!("/{}", parts.join("/"))))
}

impl IsolatedVfs {
    /// Installs and returns the singleton virtual FS provider (idempotent).
    pub fn global() -> Result<&'static Arc<Self>, AppError> {
        if let Some(vfs) = INSTANCE.get() {
            return Ok(vfs);
        }
        let vfs = Arc::new(Self::default());
        let _ = install_provider(Arc::clone(&vfs) as _);
        Ok(INSTANCE.get_or_init(|| vfs))
    }

    /// Creates a unique isolated session namespace and returns `(session_id, in_dir, tmp_dir, out_dir)`.
    pub fn new_session_dirs(&self) -> (u64, PathBuf, PathBuf, PathBuf) {
        let id = NEXT_SESSION.fetch_add(1, Ordering::Relaxed);
        let base = PathBuf::from(format!("{VIRTUAL_ROOT}/s_{id}"));
        (id, base.join("in"), base.join("tmp"), base.join("out"))
    }

    /// Mounts raw bytes as a virtual file.
    pub fn mount_bytes(&self, path: &Path, bytes: Vec<u8>) -> io::Result<()> {
        let norm = normalize_virtual(path)?;
        let len = bytes.len() as u64;
        self.budget.fetch_add(len, Ordering::Relaxed);
        let mut map = self.entries.write().unwrap_or_else(|e| e.into_inner());
        map.insert(norm, Entry::Bytes(Arc::new(RwLock::new(bytes))));
        Ok(())
    }

    /// Mounts a read-only OS file (e.g. duplicated Binder `ParcelFileDescriptor`) using zero-copy `pread`.
    #[cfg(unix)]
    pub fn mount_readonly_file(&self, path: &Path, file: File) -> io::Result<()> {
        let norm = normalize_virtual(path)?;
        let len = file.metadata()?.len();
        let mut map = self.entries.write().unwrap_or_else(|e| e.into_inner());
        map.insert(
            norm,
            Entry::ReadOnlyFd {
                file: Arc::new(file),
                len,
            },
        );
        Ok(())
    }

    /// Reads the complete bytes of a mounted/written virtual file (used to stream verified outputs
    /// to Binder `output_fds`).
    pub fn take_bytes(&self, path: &Path) -> io::Result<Vec<u8>> {
        let norm = normalize_virtual(path)?;
        let entry = self
            .entries
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .get(&norm)
            .cloned()
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "virtual output not found"))?;
        match entry {
            Entry::Bytes(buf) => Ok(buf.read().unwrap_or_else(|e| e.into_inner()).clone()),
            #[cfg(unix)]
            Entry::ReadOnlyFd { file, len } => {
                let mut stream = PreadStream { file, len, pos: 0 };
                let mut out = Vec::new();
                stream.read_to_end(&mut out)?;
                Ok(out)
            }
        }
    }

    /// Unmounts every virtual path belonging to `session_id` and reclaims memory accounting.
    pub fn clear_session(&self, session_id: u64) {
        let prefix = PathBuf::from(format!("{VIRTUAL_ROOT}/s_{session_id}"));
        let mut map = self.entries.write().unwrap_or_else(|e| e.into_inner());
        let keys: Vec<PathBuf> = map
            .keys()
            .filter(|p| p.starts_with(&prefix))
            .cloned()
            .collect();
        for key in keys {
            if let Some(Entry::Bytes(buf)) = map.remove(&key) {
                let sz = buf.read().unwrap_or_else(|e| e.into_inner()).len() as u64;
                let cur = self.budget.load(Ordering::Relaxed);
                self.budget.store(cur.saturating_sub(sz), Ordering::Relaxed);
            }
        }
    }
}

impl VirtualFsProvider for IsolatedVfs {
    fn handles(&self, path: &Path) -> bool {
        path.to_string_lossy()
            .replace('\\', "/")
            .starts_with(VIRTUAL_ROOT)
    }

    fn canonicalize(&self, path: &Path) -> io::Result<PathBuf> {
        let norm = normalize_virtual(path)?;
        if self.exists(&norm) {
            Ok(norm)
        } else {
            Err(io::Error::new(
                io::ErrorKind::NotFound,
                "virtual file not found",
            ))
        }
    }

    fn exists(&self, path: &Path) -> bool {
        let Ok(norm) = normalize_virtual(path) else {
            return false;
        };
        self.entries
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .contains_key(&norm)
    }

    fn len(&self, path: &Path) -> io::Result<u64> {
        let norm = normalize_virtual(path)?;
        let map = self.entries.read().unwrap_or_else(|e| e.into_inner());
        map.get(&norm)
            .map(Entry::byte_len)
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "virtual file not found"))
    }

    fn read_head(&self, path: &Path, max: usize) -> io::Result<Vec<u8>> {
        let norm = normalize_virtual(path)?;
        let map = self.entries.read().unwrap_or_else(|e| e.into_inner());
        let entry = map
            .get(&norm)
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "virtual file not found"))?;
        entry.read_prefix(max)
    }

    fn open_read(&self, path: &Path) -> io::Result<Box<dyn VirtualStream>> {
        let norm = normalize_virtual(path)?;
        let entry = self
            .entries
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .get(&norm)
            .cloned()
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "virtual file not found"))?;
        match entry {
            Entry::Bytes(buf) => Ok(Box::new(SharedBytesStream::open_read(
                buf,
                Arc::clone(&self.budget),
            ))),
            #[cfg(unix)]
            Entry::ReadOnlyFd { file, len } => Ok(Box::new(PreadStream { file, len, pos: 0 })),
        }
    }

    fn create_truncate(&self, path: &Path) -> io::Result<Box<dyn VirtualStream>> {
        let norm = normalize_virtual(path)?;
        let buf = Arc::new(RwLock::new(Vec::new()));
        let mut map = self.entries.write().unwrap_or_else(|e| e.into_inner());
        if let Some(Entry::Bytes(old)) = map.insert(norm, Entry::Bytes(Arc::clone(&buf))) {
            let old_len = old.read().unwrap_or_else(|e| e.into_inner()).len() as u64;
            let cur = self.budget.load(Ordering::Relaxed);
            self.budget
                .store(cur.saturating_sub(old_len), Ordering::Relaxed);
        }
        Ok(Box::new(SharedBytesStream::open_write(
            buf,
            true,
            Arc::clone(&self.budget),
        )))
    }

    fn create_new(&self, path: &Path) -> io::Result<Box<dyn VirtualStream>> {
        let norm = normalize_virtual(path)?;
        let buf = Arc::new(RwLock::new(Vec::new()));
        let mut map = self.entries.write().unwrap_or_else(|e| e.into_inner());
        if map.contains_key(&norm) {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "virtual file already exists",
            ));
        }
        map.insert(norm, Entry::Bytes(Arc::clone(&buf)));
        Ok(Box::new(SharedBytesStream::open_write(
            buf,
            false,
            Arc::clone(&self.budget),
        )))
    }

    fn copy_file(&self, from: &Path, to: &Path) -> io::Result<()> {
        let bytes = self.take_bytes(from)?;
        self.mount_bytes(to, bytes)
    }

    fn rename(&self, from: &Path, to: &Path) -> io::Result<()> {
        let src = normalize_virtual(from)?;
        let dst = normalize_virtual(to)?;
        let mut map = self.entries.write().unwrap_or_else(|e| e.into_inner());
        if map.contains_key(&dst) {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "destination already exists",
            ));
        }
        let entry = map.remove(&src).ok_or_else(|| {
            io::Error::new(io::ErrorKind::NotFound, "source virtual file not found")
        })?;
        map.insert(dst, entry);
        Ok(())
    }

    fn remove_file(&self, path: &Path) {
        if let Ok(norm) = normalize_virtual(path) {
            let mut map = self.entries.write().unwrap_or_else(|e| e.into_inner());
            if let Some(Entry::Bytes(buf)) = map.remove(&norm) {
                let sz = buf.read().unwrap_or_else(|e| e.into_inner()).len() as u64;
                let cur = self.budget.load(Ordering::Relaxed);
                self.budget.store(cur.saturating_sub(sz), Ordering::Relaxed);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::worker_runtime::WorkerRuntime;
    use application::{CancellationToken, InputDoc, NoProgress, UnitRequest};
    use domain::limits::SafetyLimits;
    use domain::naming::{DEFAULT_PATTERN, OutputNamingPattern};
    use domain::tools::combine::MergeOptions;
    use domain::{ToolId, ToolOptions};
    use quirewise_platform_android::{AndroidClock, AndroidFileStore, AndroidLogger};
    use test_support::{minimal_pdf, pdfium_dir};

    #[test]
    fn regression_isolated_vfs_writes_merged_pdfs_and_ocr_layers_without_disk_io() {
        let vfs = IsolatedVfs::global().unwrap();
        let (sid, in_dir, tmp_dir, out_dir) = vfs.new_session_dirs();
        let doc_a = in_dir.join("alpha.pdf");
        let doc_b = in_dir.join("beta.pdf");
        vfs.mount_bytes(&doc_a, minimal_pdf(2)).unwrap();
        vfs.mount_bytes(&doc_b, minimal_pdf(3)).unwrap();

        let rt = WorkerRuntime::init(
            &pdfium_dir(),
            Arc::new(AndroidFileStore),
            Arc::new(AndroidClock),
            Arc::new(AndroidLogger),
            SafetyLimits::default(),
            tmp_dir.clone(),
        )
        .unwrap();

        let merged = rt
            .run_unit(
                &UnitRequest {
                    tool: ToolId::Merge,
                    options: ToolOptions::Merge(MergeOptions::default()),
                    inputs: vec![InputDoc::new(&doc_a), InputDoc::new(&doc_b)],
                    output_dir: Some(out_dir),
                    naming_pattern: OutputNamingPattern::parse(DEFAULT_PATTERN).unwrap(),
                },
                &CancellationToken::new(),
                &NoProgress,
            )
            .unwrap();

        assert_eq!(merged.len(), 1);
        assert_eq!(merged[0].pages, Some(5));
        let bytes = vfs.take_bytes(&merged[0].path).unwrap();
        assert!(bytes.starts_with(b"%PDF-"));

        let layer = tmp_dir.join("ocr-layer.pdf");
        quirewise_engine_lopdf_ops::write_invisible_text_page(300, 400, 150, &[], &layer).unwrap();
        let bytes = vfs.take_bytes(&layer).unwrap();
        assert!(bytes.starts_with(b"%PDF-"));

        vfs.clear_session(sid);
        assert!(!vfs.exists(&merged[0].path));
        assert!(!vfs.exists(&layer));
    }
}
