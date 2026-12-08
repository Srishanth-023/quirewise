//! Engine composition for Quirewise Android.
//!
//! `build_mobile_registry_only` supplies schema metadata to the UI process without loading
//! `libpdfium.so` or touching PDF bytes. `build_mobile_worker_services` runs inside the isolated
//! PDF worker to wire all available local Rust + PDFium engines.

use application::inspect::InspectDocument;
use application::ports::{Clock, FileStore, Logger, OfficeEngines, PdfVerifier};
use application::query::{EditorPorts, QueryService};
use application::tools::{ToolDeps, register_all};
use application::{AppError, RunTool, ToolRegistry};
use domain::limits::SafetyLimits;
use quirewise_engine_export::OfficeWriter;
use quirewise_engine_lopdf_ops::{
    InstalledFonts, LopdfAttachments, LopdfEditor, LopdfForms, LopdfImages, LopdfPackager,
    LopdfPdfa, LopdfSecurity, LopdfStructure, LopdfTextDoc, LopdfToc,
};
use quirewise_engine_pdfium::PdfiumEngine;
use quirewise_engine_raster::RasterConverter;
use quirewise_engine_sign_cms::CmsEngine;
use quirewise_platform_android::AndroidWebClient;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use crate::verifier::MobileVerifier;

/// Bundled `RunTool` + `QueryService` pair for isolated worker execution.
pub struct MobileServices {
    /// Tool execution engine (`Merge`, `Rotate`, `Split`, `Compress`, `Protect`, etc.).
    pub runner: Arc<RunTool>,
    /// Read-only document inspection and rendering service.
    pub queries: Arc<QueryService>,
}

/// Builds a `ToolRegistry` backed by `ToolDeps::unavailable()` for schema inspection and pure
/// input validation in the main app process (never loads `libpdfium.so` or parses PDFs).
pub fn build_mobile_registry_only() -> Result<ToolRegistry, AppError> {
    let mut registry = ToolRegistry::new();
    register_all(&mut registry, &ToolDeps::unavailable())?;
    Ok(registry)
}

/// Loads `libpdfium.so` and wires every pure-Rust and PDFium engine available on Android.
pub fn build_mobile_worker_services(
    native_lib_dir: &Path,
    files: Arc<dyn FileStore>,
    clock: Arc<dyn Clock>,
    logger: Arc<dyn Logger>,
    limits: SafetyLimits,
    temp_dir: PathBuf,
) -> Result<MobileServices, AppError> {
    let pdfium = PdfiumEngine::load(native_lib_dir)?;
    let verifier: Arc<dyn PdfVerifier> = Arc::new(MobileVerifier::new(pdfium));
    let mut deps = ToolDeps::unavailable();
    let pdfium_arc = Arc::new(pdfium);
    let cms = Arc::new(CmsEngine::isolated());

    deps.reader = Arc::clone(&pdfium_arc) as _;
    deps.writer = Arc::clone(&pdfium_arc) as _;
    deps.outlines = Arc::clone(&pdfium_arc) as _;
    deps.text = Arc::clone(&pdfium_arc) as _;
    deps.flattener = Arc::clone(&pdfium_arc) as _;
    deps.renderer = Arc::clone(&pdfium_arc) as _;
    deps.headings = Arc::clone(&pdfium_arc) as _;
    deps.layout = Arc::clone(&pdfium_arc) as _;
    deps.repairers = vec![Arc::clone(&pdfium_arc) as _];

    deps.editor = Arc::new(LopdfEditor);
    deps.toc = Arc::new(LopdfToc);
    deps.security = Arc::new(LopdfSecurity);
    deps.packager = Arc::new(LopdfPackager);
    deps.attachments = Arc::new(LopdfAttachments);
    deps.extractor = Arc::new(LopdfImages);
    deps.textdoc = Arc::new(LopdfTextDoc);

    let raster = Arc::new(RasterConverter);
    deps.images = Arc::clone(&raster) as _;
    deps.optimizer = Arc::clone(&raster) as _;
    deps.page_images = Arc::clone(&raster) as _;
    deps.pictures = Arc::clone(&raster) as _;
    deps.skew = Arc::clone(&raster) as _;
    deps.scans = Arc::clone(&raster) as _;

    deps.docs = Arc::new(OfficeWriter);
    deps.signer = Arc::clone(&cms) as _;
    deps.signatures = Arc::clone(&cms) as _;
    deps.normalizer = Arc::new(LopdfPdfa);
    deps.ocr = Arc::new(crate::ocr_android::AndroidOcrEngine);
    deps.web = Arc::new(AndroidWebClient::offline());
    deps.verifier = verifier;

    // Desktop-only engines stay explicitly unavailable.
    deps.office = OfficeEngines {
        microsoft: ToolDeps::unavailable().office.microsoft,
        libre: ToolDeps::unavailable().office.libre,
    };

    let mut registry = ToolRegistry::new();
    register_all(&mut registry, &deps)?;

    let runner = Arc::new(RunTool::new(
        Arc::new(registry),
        deps.reader.clone(),
        Arc::clone(&files),
        clock,
        logger,
        limits,
        temp_dir,
    ));

    let inspect = InspectDocument::new(
        Arc::clone(&files),
        Arc::clone(&pdfium_arc) as _,
        Arc::new(LopdfStructure),
        limits,
    );

    let queries = Arc::new(
        QueryService::new(files, deps.reader, deps.renderer, deps.ocr, inspect, limits)
            .with_editor(EditorPorts {
                layout: deps.layout,
                forms: Arc::new(LopdfForms),
                fonts: Arc::new(InstalledFonts),
            })
            .with_signer(cms as _),
    );

    Ok(MobileServices { runner, queries })
}
