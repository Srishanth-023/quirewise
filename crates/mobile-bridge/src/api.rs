//! Flutter-facing Rust API exposed via `flutter_rust_bridge`.
//!
//! Runs exclusively in the trusted Flutter/Main App process. Keeps zero PDFium/PDF byte
//! parsing here so untrusted document parsing only occurs in Android's `isolatedProcess`.

use application::input::classify;
use application::ports::SettingsStore;
use application::recent::{RecentFiles, RecentStore};
use application::recipe::{RecipeStore, Recipes};
use application::registry::{ToolDescriptor, ToolRegistry};
use application::tool::InputDoc;
use domain::naming::{DateTimeParts, NameContext, OutputNamingPattern, sanitize_stem};
use domain::recipe::Recipe;
use domain::settings::Settings;
use domain::{ToolId, ToolOptions};
use flutter_rust_bridge::frb;
use quirewise_platform_android::{
    AndroidClock, AndroidFileStore, AndroidPaths, AndroidRecentStore, AndroidRecipeStore,
    AndroidSettingsStore, AndroidUnixClock, LogGuard, init_logging,
};
use serde::Serialize;
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};

use crate::availability::{ToolAvailability, availability_for};
use crate::services::build_mobile_registry_only;

struct AppCoreState {
    paths: AndroidPaths,
    registry: ToolRegistry,
    settings: AndroidSettingsStore,
    recents: RecentFiles,
    recipes: Recipes,
    _log_guard: Option<LogGuard>,
}

static APP_CORE: OnceLock<AppCoreState> = OnceLock::new();

#[derive(Serialize)]
struct InitSummary {
    version: String,
    tool_count: usize,
    stage_dir: PathBuf,
    inputs_dir: PathBuf,
}

#[derive(Serialize)]
struct ToolWithAvailability {
    descriptor: ToolDescriptor,
    availability: ToolAvailability,
}

#[derive(Serialize)]
struct ValidationResponse {
    valid: bool,
    total_units: Option<u64>,
    error_code: Option<String>,
    error_message: Option<String>,
}

fn core() -> Result<&'static AppCoreState, String> {
    APP_CORE
        .get()
        .ok_or_else(|| "Quirewise core has not been initialized yet.".to_owned())
}

/// Initializes `flutter_rust_bridge` runtime utilities.
#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Returns the Quirewise engine version string.
#[frb]
pub fn app_version() -> String {
    env!("CARGO_PKG_VERSION").to_owned()
}

/// Initializes app sandbox directories, logging, settings/recent/recipe stores, and the pure tool
/// metadata registry without loading `libpdfium.so` in the UI process.
#[frb]
pub fn init_mobile_core(
    files_dir: String,
    cache_dir: String,
    no_backup_dir: String,
    native_lib_dir: String,
) -> Result<String, String> {
    if let Some(existing) = APP_CORE.get() {
        let summary = InitSummary {
            version: app_version(),
            tool_count: existing.registry.len(),
            stage_dir: existing.paths.stage_dir.clone(),
            inputs_dir: existing.paths.inputs_dir.clone(),
        };
        return serde_json::to_string(&summary).map_err(|e| e.to_string());
    }

    let paths =
        AndroidPaths::from_context_dirs(files_dir, cache_dir, no_backup_dir, native_lib_dir);
    paths.ensure_dirs().map_err(|e| e.message)?;
    let log_guard = init_logging(&paths.logs_dir).ok();
    let registry = build_mobile_registry_only().map_err(|e| e.message)?;
    let settings = AndroidSettingsStore::new(paths.settings_file.clone());
    let recent_store: Arc<dyn RecentStore> =
        Arc::new(AndroidRecentStore::new(paths.recent_db.clone()));
    let settings_arc: Arc<dyn SettingsStore> = Arc::new(settings.clone());
    let files_arc = Arc::new(AndroidFileStore);
    let unix_clock = Arc::new(AndroidUnixClock);
    let recents = RecentFiles::new(recent_store, settings_arc, files_arc, unix_clock.clone());
    let recipe_store: Arc<dyn RecipeStore> =
        Arc::new(AndroidRecipeStore::new(paths.recipes_file.clone()));
    let recipes = Recipes::new(recipe_store, unix_clock);

    let tool_count = registry.len();
    let stage_dir = paths.stage_dir.clone();
    let inputs_dir = paths.inputs_dir.clone();

    let state = AppCoreState {
        paths,
        registry,
        settings,
        recents,
        recipes,
        _log_guard: log_guard,
    };
    let _ = APP_CORE.set(state);

    let summary = InitSummary {
        version: app_version(),
        tool_count,
        stage_dir,
        inputs_dir,
    };
    serde_json::to_string(&summary).map_err(|e| e.to_string())
}

/// Lists all registered tools paired with their live Android availability and JSON Schemas.
#[frb]
pub fn list_tools_with_availability_json() -> Result<String, String> {
    let entries: Vec<ToolWithAvailability> = if let Some(state) = APP_CORE.get() {
        state
            .registry
            .list()
            .into_iter()
            .map(|descriptor| {
                let availability = availability_for(descriptor.id);
                ToolWithAvailability {
                    descriptor,
                    availability,
                }
            })
            .collect()
    } else {
        let reg = build_mobile_registry_only().map_err(|e| e.message)?;
        reg.list()
            .into_iter()
            .map(|descriptor| {
                let availability = availability_for(descriptor.id);
                ToolWithAvailability {
                    descriptor,
                    availability,
                }
            })
            .collect()
    };
    serde_json::to_string(&entries).map_err(|e| e.to_string())
}

/// Validates a tool id, option JSON object, and inspected inputs without touching file bytes.
#[frb]
pub fn validate_tool_request_json(
    tool_id_json: String,
    options_json: String,
    inputs_json: String,
) -> Result<String, String> {
    let tool_id: ToolId = serde_json::from_str(&tool_id_json).map_err(|e| e.to_string())?;
    let options: ToolOptions = serde_json::from_str(&options_json).map_err(|e| e.to_string())?;
    let inputs: Vec<InputDoc> = serde_json::from_str(&inputs_json).map_err(|e| e.to_string())?;

    let reg = build_mobile_registry_only().map_err(|e| e.message)?;
    let Some(tool) = reg.get(tool_id) else {
        return serde_json::to_string(&ValidationResponse {
            valid: false,
            total_units: None,
            error_code: Some("QW-INTERNAL".to_owned()),
            error_message: Some("Unknown tool.".to_owned()),
        })
        .map_err(|e| e.to_string());
    };

    let response = match tool.validate(&inputs, &options) {
        Ok(plan) => ValidationResponse {
            valid: true,
            total_units: Some(plan.total_units),
            error_code: None,
            error_message: None,
        },
        Err(err) => ValidationResponse {
            valid: false,
            total_units: None,
            error_code: Some(err.code.as_str().to_owned()),
            error_message: Some(err.message),
        },
    };
    serde_json::to_string(&response).map_err(|e| e.to_string())
}

/// Classifies an input file strictly from its leading bytes and extension without parsing the full
/// document in the UI process.
#[frb]
pub fn classify_input_head(
    file_name: String,
    head_bytes: Vec<u8>,
) -> Result<Option<String>, String> {
    let path = PathBuf::from(&file_name);
    Ok(classify(&head_bytes, &path).map(|kind| match kind {
        application::InputKind::Pdf => "pdf".to_owned(),
        application::InputKind::Image => "image".to_owned(),
        application::InputKind::Word => "word".to_owned(),
        application::InputKind::Slides => "slides".to_owned(),
        application::InputKind::Sheet => "sheet".to_owned(),
        application::InputKind::Html => "html".to_owned(),
    }))
}

/// Loads user settings as JSON.
#[frb]
pub fn get_settings_json() -> Result<String, String> {
    let settings = core()?.settings.load().map_err(|e| e.message)?;
    serde_json::to_string(&settings).map_err(|e| e.to_string())
}

/// Validates and saves user settings atomically.
#[frb]
pub fn save_settings_json(settings_json: String) -> Result<String, String> {
    let settings: Settings = serde_json::from_str(&settings_json).map_err(|e| e.to_string())?;
    core()?.settings.save(&settings).map_err(|e| e.message)?;
    serde_json::to_string(&settings).map_err(|e| e.to_string())
}

/// Lists recent local files (path + display name + timestamp).
#[frb]
pub fn list_recent_files_json() -> Result<String, String> {
    let files = core()?.recents.list().map_err(|e| e.message)?;
    serde_json::to_string(&files).map_err(|e| e.to_string())
}

/// Records or bumps an opened document in the recent files list (if enabled in Settings).
#[frb]
pub fn record_recent_file(path: String) -> Result<(), String> {
    core()?
        .recents
        .add(std::path::Path::new(&path))
        .map_err(|e| e.message)
}

/// Clears all entries from the recent files list.
#[frb]
pub fn clear_recent_files() -> Result<(), String> {
    core()?.recents.clear().map_err(|e| e.message)
}

/// Lists saved automation recipes.
#[frb]
pub fn list_recipes_json() -> Result<String, String> {
    let list = core()?.recipes.list().map_err(|e| e.message)?;
    serde_json::to_string(&list).map_err(|e| e.to_string())
}

/// Validates and saves a recipe.
#[frb]
pub fn save_recipe_json(recipe_json: String) -> Result<String, String> {
    let recipe: Recipe = serde_json::from_str(&recipe_json).map_err(|e| e.to_string())?;
    let saved = core()?.recipes.save(recipe).map_err(|e| e.message)?;
    serde_json::to_string(&saved).map_err(|e| e.to_string())
}

/// Deletes a saved recipe by id.
#[frb]
pub fn delete_recipe(id: String) -> Result<(), String> {
    core()?.recipes.delete(&id).map_err(|e| e.message)
}

/// Renders a sanitized preview stem using the active naming pattern rules.
#[frb]
pub fn preview_output_name(
    pattern_text: String,
    source_stem: String,
    tool_label: String,
) -> Result<String, String> {
    let pattern = OutputNamingPattern::parse(&pattern_text).map_err(|e| e.to_string())?;
    let clean_stem = sanitize_stem(&source_stem);
    let now: DateTimeParts = application::ports::Clock::now(&AndroidClock);
    let ctx = NameContext {
        filename: &clean_stem,
        tool: &tool_label,
        now,
        sequence: Some(1),
        page: Some(1),
        pages: Some(1),
        bookmark: None,
        text: None,
    };
    pattern
        .render(&ctx)
        .map(|s| format!("{s}.pdf"))
        .map_err(|e| e.to_string())
}

/// Validates whether `pattern_text` is a valid output naming pattern.
#[frb]
pub fn validate_naming_pattern(pattern_text: String) -> Result<(), String> {
    OutputNamingPattern::parse(&pattern_text)
        .map(|_| ())
        .map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn list_tools_and_classify_work_without_loading_pdfium() {
        let json = list_tools_with_availability_json().unwrap();
        let parsed: serde_json::Value = serde_json::from_str(&json).unwrap();
        assert_eq!(parsed.as_array().unwrap().len(), ToolId::ALL.len());

        assert_eq!(
            classify_input_head("doc.pdf".into(), b"%PDF-1.7\n...".to_vec()).unwrap(),
            Some("pdf".to_owned())
        );
        assert_eq!(
            classify_input_head("bad.exe".into(), b"MZ...".to_vec()).unwrap(),
            None
        );
    }

    #[test]
    fn naming_preview_renders_sanitized_pdf_name() {
        let name = preview_output_name(
            "{filename} ({tool})".into(),
            "report/final".into(),
            "merged".into(),
        )
        .unwrap();
        assert!(name.ends_with(".pdf"));
        assert!(!name.contains('/'));
    }
}
