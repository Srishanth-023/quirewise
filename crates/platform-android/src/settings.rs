//! TOML-backed settings persistence with version migrations matching desktop Quirewise.

use application::AppError;
use application::ports::SettingsStore;
use domain::ErrorCode;
use domain::settings::{CURRENT_SETTINGS_VERSION, Settings};
use std::fs;
use std::io;
use std::path::PathBuf;

use crate::file_store::replace_own_file;

/// [`SettingsStore`] backed by `settings.toml` in app files directory.
#[derive(Debug, Clone)]
pub struct AndroidSettingsStore {
    path: PathBuf,
}

impl AndroidSettingsStore {
    /// Creates a store for `path`.
    pub fn new(path: PathBuf) -> Self {
        Self { path }
    }
}

fn migrate_step(table: &mut toml::Table, from: u32) -> u32 {
    match from {
        0 => {
            table.insert("version".to_owned(), toml::Value::Integer(1));
            1
        }
        1 => {
            table
                .entry("auto_download".to_owned())
                .or_insert(toml::Value::Boolean(false));
            table.insert("version".to_owned(), toml::Value::Integer(2));
            2
        }
        other => other + 1,
    }
}

fn read_version(table: &toml::Table) -> u32 {
    table
        .get("version")
        .and_then(toml::Value::as_integer)
        .and_then(|v| u32::try_from(v).ok())
        .unwrap_or(0)
}

#[derive(Debug)]
enum ParseFailure {
    TooNew,
    Unreadable,
}

impl ParseFailure {
    fn into_app_error(self) -> AppError {
        match self {
            Self::TooNew => AppError::new(
                ErrorCode::OptionInvalid,
                "The settings file was written by a newer Quirewise. Update the app or reset your settings.",
            ),
            Self::Unreadable => AppError::new(
                ErrorCode::OptionInvalid,
                "The settings file could not be read. It was set aside and defaults are in use.",
            ),
        }
    }
}

fn parse_settings(text: &str) -> Result<Settings, ParseFailure> {
    let mut table: toml::Table = text.parse().map_err(|_| ParseFailure::Unreadable)?;
    let mut version = read_version(&table);
    if version > CURRENT_SETTINGS_VERSION {
        return Err(ParseFailure::TooNew);
    }
    while version < CURRENT_SETTINGS_VERSION {
        version = migrate_step(&mut table, version);
    }
    let settings: Settings = table.try_into().map_err(|_| ParseFailure::Unreadable)?;
    settings.validate().map_err(|_| ParseFailure::Unreadable)?;
    Ok(settings)
}

impl SettingsStore for AndroidSettingsStore {
    fn load(&self) -> Result<Settings, AppError> {
        let text = match fs::read_to_string(&self.path) {
            Ok(t) => t,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Settings::default()),
            Err(e) => return Err(AppError::from_io("read settings", &e)),
        };
        match parse_settings(&text) {
            Ok(settings) => Ok(settings),
            Err(err @ ParseFailure::TooNew) => Err(err.into_app_error()),
            Err(err @ ParseFailure::Unreadable) => {
                let backup = self.path.with_extension("toml.damaged");
                let _ = fs::rename(&self.path, backup);
                Err(err.into_app_error())
            }
        }
    }

    fn save(&self, settings: &Settings) -> Result<(), AppError> {
        settings.validate()?;
        let body = toml::to_string_pretty(settings)
            .map_err(|_| AppError::internal("encoding settings"))?;
        replace_own_file(&self.path, body.as_bytes())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn defaults_and_round_trip() {
        let dir = tempdir().unwrap();
        let store = AndroidSettingsStore::new(dir.path().join("settings.toml"));
        assert_eq!(store.load().unwrap(), Settings::default());
        let updated = Settings {
            auto_download: true,
            ..Default::default()
        };
        store.save(&updated).unwrap();
        assert!(store.load().unwrap().auto_download);
    }
}
