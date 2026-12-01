//! Data transfer objects for the UI boundary. Every type here derives `JsonSchema`, and
//! `qw schema dtos` exports them so the TypeScript types are generated, never hand-written.

use domain::job::{FileStatus, JobStatus};
use domain::settings::Settings;
use domain::{ToolId, ToolOptions};
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

use crate::error::AppError;
use crate::input::{SNIFF_BYTES, classify};
use crate::inspect::{DocumentReport, Suggestion, suggest_for_batch};
use crate::ports::FileStore;
use crate::query::Thumbnail;
use crate::recent::RecentFile;
use crate::registry::ToolDescriptor;
use crate::runtime::Password;
use crate::tool::{InputKind, OutputArtifact};

/// One file the user added, with an optional password for this session.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct InputRef {
    /// Path of the file.
    pub path: PathBuf,
    /// Password, held in UI memory for the session only.
    pub password: Option<Password>,
}

/// Asks the core to run a tool over a batch of files.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct RunBatchRequest {
    /// Tool id.
    pub tool: ToolId,
    /// Options for the tool.
    pub options: ToolOptions,
    /// Files, in the order the user arranged them.
    pub inputs: Vec<InputRef>,
    /// Output folder, or `None` to stage and deliver to Downloads.
    pub output_dir: Option<PathBuf>,
    /// Naming pattern, or `None` for the one in settings.
    pub naming_pattern: Option<String>,
    /// Override for automatic saving to Downloads; `None` uses the saved setting.
    #[serde(default)]
    pub auto_download: Option<bool>,
}

/// Where one tool may sit in a recipe.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct RecipeRoleEntry {
    /// The tool.
    pub tool: ToolId,
    /// Its place in a chain.
    pub role: domain::recipe::ChainRole,
}

/// A folder to run a recipe on.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct FolderRef {
    /// The folder.
    pub path: PathBuf,
    /// Also take files from sub-folders.
    pub recursive: bool,
}

/// Asks the core to run a recipe on files, a folder or both.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct RunRecipeRequest {
    /// The recipe, as the UI shows it. It need not be saved.
    pub recipe: domain::recipe::Recipe,
    /// Files to run it on.
    pub inputs: Vec<InputRef>,
    /// A folder to run it on, added to `inputs`.
    pub folder: Option<FolderRef>,
    /// Output folder, or `None` to stage and deliver to Downloads.
    pub output_dir: Option<PathBuf>,
    /// Naming pattern, or `None` for the one in settings.
    pub naming_pattern: Option<String>,
    /// Override for automatic saving to Downloads; `None` uses the saved setting.
    #[serde(default)]
    pub auto_download: Option<bool>,
}

/// What `classify_inputs` learned about one dropped path.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct InputSummary {
    /// The path as given.
    pub path: PathBuf,
    /// File name for display.
    pub name: String,
    /// Detected kind, or `None` when the file is not a PDF or a supported image.
    pub kind: Option<InputKindDto>,
    /// Why the file cannot be used, when it cannot.
    pub error: Option<AppError>,
    /// Last modified time in seconds since 1970, when the file system reports one. The UI sorts
    /// by it.
    pub modified: Option<u64>,
}

/// Wire form of [`InputKind`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "kebab-case")]
pub enum InputKindDto {
    /// A PDF document.
    Pdf,
    /// A raster image.
    Image,
    /// A word processor document.
    Word,
    /// A presentation.
    Slides,
    /// A spreadsheet.
    Sheet,
    /// A web page saved as a file.
    Html,
}

impl From<InputKind> for InputKindDto {
    fn from(kind: InputKind) -> Self {
        match kind {
            InputKind::Pdf => Self::Pdf,
            InputKind::Image => Self::Image,
            InputKind::Word => Self::Word,
            InputKind::Slides => Self::Slides,
            InputKind::Sheet => Self::Sheet,
            InputKind::Html => Self::Html,
        }
    }
}

/// Result of classifying a drop.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct DropAnalysis {
    /// One entry per dropped path.
    pub files: Vec<InputSummary>,
    /// Tools worth suggesting for this combination of files.
    pub suggestions: Vec<Suggestion>,
}

/// Classifies dropped paths by magic bytes only. No parser touches the files.
pub fn classify_inputs(files: &dyn FileStore, paths: &[PathBuf]) -> DropAnalysis {
    let mut summaries = Vec::with_capacity(paths.len());
    let mut kinds = Vec::new();
    for path in paths {
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_default();
        let outcome = classify_one(files, path);
        let (kind, error) = match outcome {
            Ok(kind) => {
                kinds.push(kind);
                (Some(kind.into()), None)
            }
            Err(error) => (None, Some(error)),
        };
        summaries.push(InputSummary {
            path: path.clone(),
            name,
            kind,
            error,
            modified: files.modified_unix(path),
        });
    }
    DropAnalysis {
        files: summaries,
        suggestions: suggest_for_batch(&kinds),
    }
}

fn classify_one(files: &dyn FileStore, path: &Path) -> Result<InputKind, AppError> {
    domain::path_rules::check_path_text(
        &path.to_string_lossy(),
        domain::path_rules::UncPolicy::UserPicked,
    )?;
    let canonical = files.canonicalize(path)?;
    let head = files.read_head(&canonical, SNIFF_BYTES)?;
    classify(&head, &canonical).ok_or_else(|| {
        AppError::new(
            domain::ErrorCode::InputNotPdf,
            "This file is not a PDF, an image, an Office document or a web page Quirewise can convert.",
        )
    })
}

/// Progress and results of a running batch, pushed to the UI as events.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
#[serde(tag = "type", rename_all = "kebab-case")]
pub enum BatchEvent {
    /// A unit reported progress.
    Progress {
        /// Job id.
        job: u64,
        /// Index of the unit (file) within the job.
        unit: usize,
        /// Units done, for example pages.
        done: u64,
        /// Units total.
        total: u64,
    },
    /// A unit finished.
    UnitFinished {
        /// Job id.
        job: u64,
        /// Index of the unit.
        unit: usize,
        /// Resulting status.
        status: FileStatus,
        /// Error, when it did not finish.
        error: Option<AppError>,
        /// Outputs, when it finished.
        outputs: Vec<OutputArtifact>,
        /// True when outputs are already saved to their final destination (auto-download or
        /// chosen output folder); false when staged waiting for Download.
        #[serde(default)]
        saved: bool,
    },
    /// The whole job finished.
    JobFinished {
        /// Job id.
        job: u64,
        /// Overall status.
        status: JobStatus,
    },
}

/// Every type the UI needs, so one schema export generates all TypeScript types.
///
/// Fields carry no doc comments on purpose: a description next to a `$ref` makes the type
/// generator emit a duplicate inline type for each field.
#[derive(Debug, JsonSchema)]
// Fields are read only by the schema derive, and carry no docs on purpose (see above).
#[allow(dead_code, missing_docs)]
pub struct IpcTypes {
    pub document_report: DocumentReport,
    pub thumbnail: Thumbnail,
    pub recent_file: RecentFile,
    pub tool_descriptor: ToolDescriptor,
    pub drop_analysis: DropAnalysis,
    pub batch_event: BatchEvent,
    pub settings: Settings,
    pub app_error: AppError,
    pub output_artifact: OutputArtifact,
    pub downloaded_output: DownloadedOutput,
    pub run_batch_request: RunBatchRequest,
    pub component_entry: domain::components::ComponentEntry,
    pub component_progress: ComponentProgress,
    pub form_field: domain::forms::FormField,
    pub field_suggestion: domain::forms::FieldSuggestion,
    pub text_block: domain::forms::TextBlock,
    pub edit_pdf_options: domain::tools::editor::EditPdfOptions,
    pub annotate_options: domain::tools::editor::AnnotateOptions,
    pub fill_sign_options: domain::tools::editor::FillSignOptions,
    pub sign_pdf_options: domain::tools::editor::SignPdfOptions,
    pub create_forms_options: domain::tools::editor::CreateFormsOptions,
    pub redact_options: domain::tools::redact::RedactOptions,
    pub redact_match: domain::tools::redact::RedactMatch,
    pub stored_certificate: crate::signing::StoredCertificate,
    pub saved_signature: domain::signatures::SavedSignature,
    pub new_saved_signature: domain::signatures::NewSavedSignature,
    pub ai_catalog: AiCatalog,
    pub ai_options: domain::tools::ai::AiOptions,
    pub smart_split_options: domain::tools::ai::SmartSplitOptions,
    pub split_part: domain::tools::ai::SplitPart,
    pub recipe: domain::recipe::Recipe,
    pub recipe_step: domain::recipe::RecipeStep,
    pub recipe_role: RecipeRoleEntry,
    pub run_recipe_request: RunRecipeRequest,
    pub explorer_item: domain::explorer::MenuItem,
    pub launch: domain::explorer::Launch,
}

/// Result of saving a staged output file into the Downloads folder.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct DownloadedOutput {
    /// Original staged path that was requested.
    pub source: PathBuf,
    /// Final path where the file was saved in Downloads.
    pub path: PathBuf,
}

/// What the tools that use the language model can be told to use.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, JsonSchema)]
pub struct AiCatalog {
    /// The models that can be downloaded, each with its license.
    pub models: Vec<domain::tools::ai::AiModel>,
    /// The languages that can be written.
    pub languages: Vec<domain::tools::ai::Language>,
    /// The id of the model used when none is chosen.
    pub default_model: String,
    /// The address Ollama listens on unless told otherwise.
    pub default_ollama_url: String,
}

/// The models and languages of the catalog.
pub fn ai_catalog() -> AiCatalog {
    AiCatalog {
        models: domain::tools::ai::MODELS.to_vec(),
        languages: domain::tools::ai::LANGUAGES.to_vec(),
        default_model: domain::tools::ai::DEFAULT_MODEL.to_owned(),
        default_ollama_url: domain::tools::ai::DEFAULT_OLLAMA_URL.to_owned(),
    }
}

/// Progress of a component download, pushed to the UI as an event.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct ComponentProgress {
    /// The component being installed.
    pub id: String,
    /// Bytes downloaded so far.
    pub done: u64,
    /// Bytes in the download.
    pub total: u64,
}

/// JSON Schema of all UI types, as pretty JSON text.
pub fn ipc_schema_json() -> String {
    let schema = schemars::schema_for!(IpcTypes);
    serde_json::to_string_pretty(&schema).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testing::MemoryFiles;

    fn files() -> MemoryFiles {
        let f = MemoryFiles::default();
        f.put("C:\\a.pdf", b"%PDF-1.7");
        f.put("C:\\b.pdf", b"%PDF-1.4");
        f.put("C:\\p.png", b"\x89PNG\r\n\x1a\n");
        f.put("C:\\z.zip", b"PK\x03\x04");
        f
    }

    fn p(s: &str) -> PathBuf {
        PathBuf::from(s)
    }

    #[test]
    fn two_pdfs_suggest_merge() {
        let a = classify_inputs(&files(), &[p("C:\\a.pdf"), p("C:\\b.pdf")]);
        assert_eq!(a.suggestions, vec![Suggestion::Merge]);
        assert!(a.files.iter().all(|f| f.kind == Some(InputKindDto::Pdf)));
    }

    #[test]
    fn the_modified_time_is_reported_when_known() {
        let a = classify_inputs(&files(), &[p("C:\\a.pdf"), p("C:\\missing.pdf")]);
        assert_eq!(a.files[0].modified, Some(1_700_000_000));
        assert_eq!(a.files[1].modified, None);
    }

    #[test]
    fn images_suggest_images_to_pdf() {
        let a = classify_inputs(&files(), &[p("C:\\p.png")]);
        assert_eq!(a.suggestions, vec![Suggestion::ImagesToPdf]);
        assert_eq!(a.files[0].kind, Some(InputKindDto::Image));
    }

    #[test]
    fn unusable_files_carry_a_reason_and_do_not_affect_suggestions() {
        let a = classify_inputs(
            &files(),
            &[p("C:\\z.zip"), p("C:\\missing.pdf"), p("C:\\a.pdf")],
        );
        assert_eq!(
            a.files[0].error.as_ref().map(|e| e.code),
            Some(domain::ErrorCode::InputNotPdf)
        );
        assert_eq!(
            a.files[1].error.as_ref().map(|e| e.code),
            Some(domain::ErrorCode::PathDenied)
        );
        assert_eq!(a.files[2].kind, Some(InputKindDto::Pdf));
        assert!(a.suggestions.is_empty());
        assert_eq!(a.files[0].name, "z.zip");
    }

    #[test]
    fn the_schema_covers_every_ui_type() {
        let json = ipc_schema_json();
        for name in [
            "DocumentReport",
            "Thumbnail",
            "RecentFile",
            "ToolDescriptor",
            "DropAnalysis",
            "BatchEvent",
            "Settings",
            "AppError",
            "OutputArtifact",
            "RunBatchRequest",
        ] {
            assert!(json.contains(&format!("\"{name}\"")), "schema lacks {name}");
        }
    }
}
