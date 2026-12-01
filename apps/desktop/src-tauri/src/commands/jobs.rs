//! Batch job commands. Progress and results arrive as `batch` events.

use application::dto::RunBatchRequest;
use application::{AppError, InputDoc};
use domain::DomainError;
use domain::naming::OutputNamingPattern;
use infrastructure::{BatchRequest, DeliveryMode};
use tauri::State;

use crate::state::AppState;

/// Starts a batch and returns its job id.
#[tauri::command(async)]
pub fn run_batch(state: State<'_, AppState>, request: RunBatchRequest) -> Result<u64, AppError> {
    let tool = state.registry.get(request.tool).ok_or_else(|| {
        AppError::new(
            domain::ErrorCode::ComponentMissing,
            format!("The {} tool is not available in this build.", request.tool),
        )
    })?;
    if request.options.tool_id() != request.tool {
        return Err(DomainError::option("options", "they belong to a different tool").into());
    }
    let settings = state.settings.load()?;
    let pattern = match &request.naming_pattern {
        Some(text) => OutputNamingPattern::parse(text)?,
        None => settings.naming_pattern,
    };
    let auto_download = request.auto_download.unwrap_or(settings.auto_download);
    let delivery = if request.output_dir.is_some() {
        DeliveryMode::Direct
    } else if auto_download {
        DeliveryMode::AutoDownload
    } else {
        DeliveryMode::StageOnly
    };
    let without_files = request.inputs.is_empty() && tool.runs_without_files(&request.options);
    let inputs = request
        .inputs
        .into_iter()
        .map(|i| InputDoc {
            path: i.path,
            password: i.password,
            page_count: None,
        })
        .collect();
    Ok(state.jobs.start(BatchRequest {
        tool: request.tool,
        mode: tool.input_mode(),
        options: request.options,
        inputs,
        output_dir: request.output_dir,
        naming_pattern: pattern,
        without_files,
        recipe: None,
        delivery,
    }))
}

/// Asks a running job to stop. Files already finished keep their results.
#[tauri::command(async)]
pub fn cancel_job(state: State<'_, AppState>, job: u64) -> bool {
    state.jobs.cancel(job)
}

/// Runs again only the files that failed.
#[tauri::command(async)]
pub fn retry_failed(state: State<'_, AppState>, job: u64) -> Result<(), AppError> {
    state.jobs.retry_failed(job)
}
