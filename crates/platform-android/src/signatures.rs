//! Saved signatures stored sealed via [`SecretVault`] in `noBackupFilesDir`.

use application::AppError;
use application::ports::{SecretVault, SignatureStore};
use domain::ErrorCode;
use domain::signatures::{MAX_SAVED, NewSavedSignature, SavedSignature};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

const EXTENSION: &str = "qwsig";
static COUNTER: AtomicU64 = AtomicU64::new(0);

/// [`SignatureStore`] keeping one Keystore-sealed file per saved signature.
#[derive(Clone)]
pub struct AndroidSignatureStore {
    dir: PathBuf,
    vault: Arc<dyn SecretVault>,
}

impl AndroidSignatureStore {
    /// Stores sealed signatures inside `dir`, encrypted by `vault`.
    pub fn new(dir: PathBuf, vault: Arc<dyn SecretVault>) -> Self {
        Self { dir, vault }
    }

    fn file(&self, id: &str) -> PathBuf {
        self.dir.join(format!("{id}.{EXTENSION}"))
    }

    fn read(&self, path: &Path) -> Result<SavedSignature, AppError> {
        let sealed = fs::read(path).map_err(|e| AppError::from_io("read a saved signature", &e))?;
        let plain = self.vault.unprotect(&sealed)?;
        serde_json::from_slice(&plain)
            .map_err(|_| AppError::new(ErrorCode::Internal, "A saved signature is damaged."))
    }

    fn files(&self) -> Vec<(PathBuf, std::time::SystemTime)> {
        let Ok(entries) = fs::read_dir(&self.dir) else {
            return Vec::new();
        };
        let mut files: Vec<(PathBuf, std::time::SystemTime)> = entries
            .flatten()
            .filter(|e| e.path().extension().is_some_and(|x| x == EXTENSION))
            .map(|e| {
                let modified = e
                    .metadata()
                    .and_then(|m| m.modified())
                    .unwrap_or(std::time::UNIX_EPOCH);
                (e.path(), modified)
            })
            .collect();
        files.sort_by(|a, b| a.1.cmp(&b.1).then(a.0.cmp(&b.0)));
        files
    }
}

fn new_id() -> String {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    let mut hasher = Sha256::new();
    hasher.update(nanos.to_le_bytes());
    hasher.update(std::process::id().to_le_bytes());
    hasher.update(COUNTER.fetch_add(1, Ordering::SeqCst).to_le_bytes());
    hasher
        .finalize()
        .iter()
        .take(8)
        .map(|b| format!("{b:02x}"))
        .collect()
}

fn valid_id(id: &str) -> bool {
    id.len() == 16 && id.chars().all(|c| c.is_ascii_hexdigit())
}

impl SignatureStore for AndroidSignatureStore {
    fn list(&self) -> Result<Vec<SavedSignature>, AppError> {
        let mut out = Vec::new();
        for (path, _) in self.files() {
            if let Ok(signature) = self.read(&path) {
                out.push(signature);
            }
        }
        Ok(out)
    }

    fn save(&self, new: &NewSavedSignature) -> Result<SavedSignature, AppError> {
        new.validate()?;
        if self.files().len() >= MAX_SAVED {
            return Err(AppError::new(
                ErrorCode::OptionInvalid,
                format!("You can keep at most {MAX_SAVED} signatures. Delete one first."),
            ));
        }
        let saved = SavedSignature {
            id: new_id(),
            name: new.name.trim().to_owned(),
            kind: new.kind,
            aspect: new.aspect,
            source: new.source.clone(),
        };
        let json =
            serde_json::to_vec(&saved).map_err(|_| AppError::internal("saving the signature"))?;
        let sealed = self.vault.protect(&json)?;
        fs::create_dir_all(&self.dir)
            .map_err(|e| AppError::from_io("create the signatures folder", &e))?;
        let target = self.file(&saved.id);
        let temp = self.dir.join(format!("{}.tmp", saved.id));
        {
            let mut out =
                fs::File::create(&temp).map_err(|e| AppError::from_io("save the signature", &e))?;
            out.write_all(&sealed)
                .and_then(|()| out.sync_all())
                .map_err(|e| {
                    let _ = fs::remove_file(&temp);
                    AppError::from_io("save the signature", &e)
                })?;
        }
        fs::rename(&temp, &target).map_err(|e| {
            let _ = fs::remove_file(&temp);
            AppError::from_io("save the signature", &e)
        })?;
        Ok(saved)
    }

    fn delete(&self, id: &str) -> Result<(), AppError> {
        if !valid_id(id) {
            return Ok(());
        }
        match fs::remove_file(self.file(id)) {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(AppError::from_io("delete the signature", &e)),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::vault::{AndroidSecretVault, KeystoreBackend};
    use domain::signatures::SavedKind;
    use domain::tools::editor::{SignatureSource, TextStyle};
    use tempfile::tempdir;

    struct XorBackend;
    impl KeystoreBackend for XorBackend {
        fn seal(&self, plain: &[u8]) -> Result<Vec<u8>, AppError> {
            Ok(plain.iter().map(|b| b ^ 0x5A).collect())
        }
        fn unseal(&self, sealed: &[u8]) -> Result<Vec<u8>, AppError> {
            Ok(sealed.iter().map(|b| b ^ 0x5A).collect())
        }
    }

    #[test]
    fn saves_sealed_signatures_and_deletes_only_valid_ids() {
        let dir = tempdir().unwrap();
        let vault = Arc::new(AndroidSecretVault::with_backend(Arc::new(XorBackend)));
        let store = AndroidSignatureStore::new(dir.path().join("sigs"), vault);
        let created = store
            .save(&NewSavedSignature {
                name: "Test".into(),
                kind: SavedKind::Signature,
                aspect: 2.5,
                source: SignatureSource::Typed {
                    text: "Quirewise".into(),
                    style: TextStyle::default(),
                },
            })
            .unwrap();
        assert_eq!(store.list().unwrap().len(), 1);
        store.delete("../escape").unwrap();
        assert_eq!(store.list().unwrap().len(), 1);
        store.delete(&created.id).unwrap();
        assert!(store.list().unwrap().is_empty());
    }
}
