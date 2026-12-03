//! On-demand non-executable component store for Android (AI GGUF models and OCR tessdata only;
//! Android W^X rules prohibit dynamically downloading executable binaries).

use application::AppError;
use application::ports::ComponentStore;
use domain::components::ComponentEntry;
use std::fs;
use std::path::PathBuf;

/// Read-only registry of verified data components under `components_dir`.
#[derive(Debug, Clone)]
pub struct AndroidComponentStore {
    root: PathBuf,
}

impl AndroidComponentStore {
    /// Creates a store pointing at `root`.
    pub fn new(root: PathBuf) -> Self {
        Self { root }
    }

    fn safe_component_dir(&self, id: &str) -> Option<PathBuf> {
        if id.is_empty()
            || !id
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        {
            return None;
        }
        Some(self.root.join(id))
    }
}

impl ComponentStore for AndroidComponentStore {
    fn installed(&self) -> Result<Vec<ComponentEntry>, AppError> {
        let Ok(entries) = fs::read_dir(&self.root) else {
            return Ok(Vec::new());
        };
        let mut list = Vec::new();
        for entry in entries.flatten() {
            let manifest = entry.path().join("manifest.json");
            if let Ok(bytes) = fs::read(&manifest)
                && let Ok(parsed) = serde_json::from_slice::<ComponentEntry>(&bytes)
            {
                list.push(parsed);
            }
        }
        Ok(list)
    }

    fn locate(&self, id: &str) -> Option<PathBuf> {
        let dir = self.safe_component_dir(id)?;
        if dir.is_dir() { Some(dir) } else { None }
    }
}
