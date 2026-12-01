//! Quirewise desktop entry point. Commands live in `commands`, the event bridge in `events`.
#![forbid(unsafe_code)]
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod commands;
mod events;
mod state;

use events::TauriSink;
use state::AppState;
use std::sync::Arc;
use tauri::Manager;

fn main() {
    let result = tauri::Builder::default()
        // First, so a second start hands over its command line before anything else is set up.
        .plugin(tauri_plugin_single_instance::init(|app, args, cwd| {
            commands::explorer::forward_launch(app, &args, &cwd);
        }))
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .setup(|app| {
            let sink = Arc::new(TauriSink::new(app.handle().clone()));
            let downloads_dir = app.path().download_dir().ok();
            let state = AppState::build(sink, downloads_dir).map_err(|e| e.to_string())?;
            app.manage(state);
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            commands::explorer::explorer_status,
            commands::explorer::explorer_tools,
            commands::explorer::explorer_enable,
            commands::explorer::explorer_disable,
            commands::explorer::take_launch,
            commands::system::app_version,
            commands::system::list_tools,
            commands::system::pick_files,
            commands::system::pick_paths,
            commands::system::pick_folder,
            commands::documents::classify_inputs,
            commands::documents::inspect_document,
            commands::documents::render_thumbnail,
            commands::documents::ocr_languages,
            commands::editor::editor_fonts,
            commands::editor::form_fields,
            commands::editor::suggest_fields,
            commands::editor::text_blocks,
            commands::editor::redact_matches,
            commands::editor::list_certificates,
            commands::editor::signatures_list,
            commands::editor::signature_save,
            commands::editor::signature_delete,
            commands::scan::scan_available,
            commands::scan::scan_acquire,
            commands::scan::save_capture,
            commands::recent::recent_list,
            commands::recent::recent_add,
            commands::recent::recent_clear,
            commands::recipes::recipes_list,
            commands::recipes::recipe_save,
            commands::recipes::recipe_delete,
            commands::recipes::recipe_rename,
            commands::recipes::recipe_export,
            commands::recipes::recipe_import,
            commands::recipes::recipe_roles,
            commands::recipes::folder_files,
            commands::recipes::run_recipe,
            commands::settings::get_settings,
            commands::settings::save_settings,
            commands::jobs::run_batch,
            commands::jobs::cancel_job,
            commands::jobs::retry_failed,
            commands::components::components_installed,
            commands::components::components_available,
            commands::ai::ai_catalog,
            commands::ai::ai_models,
            commands::ai::smart_split_preview,
            commands::ai::redact_suggestions,
            commands::components::component_install,
            commands::components::component_import,
            commands::components::component_remove,
            commands::system::open_output,
            commands::system::reveal_output,
            commands::system::download_outputs,
        ])
        .run(tauri::generate_context!());
    if let Err(err) = result {
        eprintln!("Quirewise failed to start: {err}");
        std::process::exit(1);
    }
}
