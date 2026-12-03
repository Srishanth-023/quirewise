//! JSON-file recipe store for Android.

use application::AppError;
use application::recipe::RecipeStore;
use domain::recipe::Recipe;
use std::fs;
use std::io;
use std::path::PathBuf;

use crate::file_store::replace_own_file;

/// [`RecipeStore`] stored inside `filesDir/recipes.json`.
#[derive(Debug, Clone)]
pub struct AndroidRecipeStore {
    path: PathBuf,
}

impl AndroidRecipeStore {
    /// Creates a store backed by `path`.
    pub fn new(path: PathBuf) -> Self {
        Self { path }
    }
}

impl RecipeStore for AndroidRecipeStore {
    fn load(&self) -> Result<Vec<Recipe>, AppError> {
        match fs::read(&self.path) {
            Ok(bytes) => match serde_json::from_slice(&bytes) {
                Ok(list) => Ok(list),
                Err(_) => {
                    let _ = fs::rename(&self.path, self.path.with_extension("damaged"));
                    Ok(Vec::new())
                }
            },
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(Vec::new()),
            Err(e) => Err(AppError::from_io("read your recipes", &e)),
        }
    }

    fn save(&self, recipes: &[Recipe]) -> Result<(), AppError> {
        let bytes = serde_json::to_vec_pretty(recipes)
            .map_err(|_| AppError::internal("saving your recipes"))?;
        replace_own_file(&self.path, &bytes)
    }
}
