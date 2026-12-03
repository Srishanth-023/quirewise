//! Execution runtime used inside Android `PdfWorkerService` (`isolatedProcess`) and in host
//! integration tests.

use application::ports::{Clock, FileStore, Logger};
use application::query::{DocumentQuery, QueryResult, QueryRunner};
use application::run_tool::{UnitRequest, UnitRunner};
use application::{AppError, CancellationToken, NoProgress, ProgressSink};
use domain::limits::SafetyLimits;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use crate::services::{MobileServices, build_mobile_worker_services};

/// Owns loaded PDFium + pure-Rust services inside the worker process.
pub struct WorkerRuntime {
    services: MobileServices,
}

impl WorkerRuntime {
    /// Initializes native PDFium + pure-Rust services for the worker process.
    pub fn init(
        native_lib_dir: &Path,
        files: Arc<dyn FileStore>,
        clock: Arc<dyn Clock>,
        logger: Arc<dyn Logger>,
        limits: SafetyLimits,
        temp_dir: PathBuf,
    ) -> Result<Self, AppError> {
        if !application::vfs::is_virtual(&temp_dir) {
            let _ = std::fs::create_dir_all(&temp_dir);
        }
        let services =
            build_mobile_worker_services(native_lib_dir, files, clock, logger, limits, temp_dir)?;
        Ok(Self { services })
    }

    /// Executes a read-only `DocumentQuery` (inspect, thumbnail/page render, outline, text, etc.).
    pub fn query(
        &self,
        query: &DocumentQuery,
        cancel: &CancellationToken,
    ) -> Result<QueryResult, AppError> {
        self.services.queries.query(query, cancel)
    }

    /// Executes a tool run (`UnitRequest`) and returns verified output artifacts.
    pub fn run_unit(
        &self,
        request: &UnitRequest,
        cancel: &CancellationToken,
        progress: &dyn ProgressSink,
    ) -> Result<Vec<application::OutputArtifact>, AppError> {
        self.services.runner.run_unit(request, cancel, progress)
    }

    /// Serializes query execution from/to JSON for JNI/Binder boundary calls.
    pub fn query_json(&self, query_json: &str) -> Result<String, AppError> {
        let query: DocumentQuery = serde_json::from_str(query_json)
            .map_err(|e| AppError::internal(&format!("decoding document query: {e}")))?;
        let result = self.query(&query, &CancellationToken::new())?;
        serde_json::to_string(&result)
            .map_err(|e| AppError::internal(&format!("encoding query result: {e}")))
    }

    /// Serializes tool execution from/to JSON for JNI/Binder boundary calls.
    pub fn run_unit_json(&self, request_json: &str) -> Result<String, AppError> {
        let request: UnitRequest = serde_json::from_str(request_json)
            .map_err(|e| AppError::internal(&format!("decoding tool request: {e}")))?;
        let artifacts = self.run_unit(&request, &CancellationToken::new(), &NoProgress)?;
        serde_json::to_string(&artifacts)
            .map_err(|e| AppError::internal(&format!("encoding output artifacts: {e}")))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use application::{InputDoc, Password};
    use domain::naming::DEFAULT_PATTERN;
    use domain::secret::Secret;
    use domain::tools::combine::MergeOptions;
    use domain::tools::common::RightAngle;
    use domain::tools::optimize::CompressOptions;
    use domain::tools::pages::{ExtractPagesOptions, RemovePagesOptions};
    use domain::tools::rotate::RotateOptions;
    use domain::tools::secure::{ProtectOptions, UnlockOptions};
    use domain::{PageRange, ToolId, ToolOptions};
    use quirewise_platform_android::{AndroidClock, AndroidFileStore, AndroidLogger};
    use tempfile::tempdir;
    use test_support::{minimal_pdf, pdfium_dir};

    fn runtime(temp: &Path) -> WorkerRuntime {
        WorkerRuntime::init(
            &pdfium_dir(),
            Arc::new(AndroidFileStore),
            Arc::new(AndroidClock),
            Arc::new(AndroidLogger),
            SafetyLimits::default(),
            temp.to_path_buf(),
        )
        .unwrap()
    }

    fn pattern() -> domain::naming::OutputNamingPattern {
        domain::naming::OutputNamingPattern::parse(DEFAULT_PATTERN).unwrap()
    }

    #[test]
    fn phase1_slice_inspect_render_merge_and_rotate_work_end_to_end() {
        let dir = tempdir().unwrap();
        let rt = runtime(&dir.path().join("tmp"));

        let a = dir.path().join("a.pdf");
        let b = dir.path().join("b.pdf");
        std::fs::write(
            &a,
            test_support::pdfs::pdf_with_texts(&["Alpha 1", "Alpha 2"]),
        )
        .unwrap();
        std::fs::write(&b, minimal_pdf(3)).unwrap();
        let out_dir = dir.path().join("stage");

        // 1. Inspect
        let inspect_res = rt
            .query(
                &DocumentQuery::Inspect {
                    path: a.clone(),
                    password: None,
                },
                &CancellationToken::new(),
            )
            .unwrap();
        match inspect_res {
            QueryResult::Inspect(report) => assert_eq!(report.page_count, 2),
            other => panic!("unexpected inspect result: {other:?}"),
        }

        // 2. Render PNG thumbnail
        let thumb_res = rt
            .query(
                &DocumentQuery::Thumbnail {
                    path: a.clone(),
                    password: None,
                    page: 0,
                    max_edge: 400,
                },
                &CancellationToken::new(),
            )
            .unwrap();
        match thumb_res {
            QueryResult::Thumbnail(t) => assert_eq!(&t.png.0[1..4], b"PNG"),
            other => panic!("unexpected thumbnail result: {other:?}"),
        }

        // 3. Merge A + B -> verify 5 pages
        let merge_req = UnitRequest {
            tool: ToolId::Merge,
            options: ToolOptions::Merge(MergeOptions::default()),
            inputs: vec![InputDoc::new(&a), InputDoc::new(&b)],
            output_dir: Some(out_dir.clone()),
            naming_pattern: pattern(),
        };
        let merged = rt
            .run_unit(&merge_req, &CancellationToken::new(), &NoProgress)
            .unwrap();
        assert_eq!(merged.len(), 1);
        assert_eq!(merged[0].pages, Some(5));
        assert!(merged[0].path.is_file());

        // 4. Rotate merged PDF page 1 by 90 deg
        let rotate_req = UnitRequest {
            tool: ToolId::Rotate,
            options: ToolOptions::Rotate(RotateOptions {
                pages: PageRange::parse("1").unwrap(),
                angle: RightAngle::Deg90,
            }),
            inputs: vec![InputDoc::new(&merged[0].path)],
            output_dir: Some(out_dir.clone()),
            naming_pattern: pattern(),
        };
        let rotated = rt
            .run_unit(&rotate_req, &CancellationToken::new(), &NoProgress)
            .unwrap();
        assert_eq!(rotated.len(), 1);
        assert_eq!(rotated[0].pages, Some(5));

        match rt
            .query(
                &DocumentQuery::Inspect {
                    path: rotated[0].path.clone(),
                    password: None,
                },
                &CancellationToken::new(),
            )
            .unwrap()
        {
            QueryResult::Inspect(report) => assert_eq!(report.pages[0].rotation, 90),
            other => panic!("unexpected inspect: {other:?}"),
        }
    }

    #[test]
    fn phase2_core_tools_extract_remove_compress_protect_unlock_run_without_qpdf() {
        let dir = tempdir().unwrap();
        let rt = runtime(&dir.path().join("tmp"));
        let src = dir.path().join("src.pdf");
        std::fs::write(&src, minimal_pdf(4)).unwrap();
        let out_dir = dir.path().join("stage");

        let extracted = rt
            .run_unit(
                &UnitRequest {
                    tool: ToolId::ExtractPages,
                    options: ToolOptions::ExtractPages(ExtractPagesOptions {
                        pages: PageRange::parse("2-3").unwrap(),
                        one_file: true,
                    }),
                    inputs: vec![InputDoc::new(&src)],
                    output_dir: Some(out_dir.clone()),
                    naming_pattern: pattern(),
                },
                &CancellationToken::new(),
                &NoProgress,
            )
            .unwrap();
        assert_eq!(extracted[0].pages, Some(2));

        let removed = rt
            .run_unit(
                &UnitRequest {
                    tool: ToolId::RemovePages,
                    options: ToolOptions::RemovePages(RemovePagesOptions {
                        pages: PageRange::parse("1").unwrap(),
                    }),
                    inputs: vec![InputDoc::new(&src)],
                    output_dir: Some(out_dir.clone()),
                    naming_pattern: pattern(),
                },
                &CancellationToken::new(),
                &NoProgress,
            )
            .unwrap();
        assert_eq!(removed[0].pages, Some(3));

        let compressed = rt
            .run_unit(
                &UnitRequest {
                    tool: ToolId::Compress,
                    options: ToolOptions::Compress(CompressOptions::default()),
                    inputs: vec![InputDoc::new(&src)],
                    output_dir: Some(out_dir.clone()),
                    naming_pattern: pattern(),
                },
                &CancellationToken::new(),
                &NoProgress,
            )
            .unwrap();
        assert_eq!(compressed[0].pages, Some(4));

        let protected = rt
            .run_unit(
                &UnitRequest {
                    tool: ToolId::Protect,
                    options: ToolOptions::Protect(ProtectOptions {
                        user_password: Some(Secret::new("pass123")),
                        owner_password: None,
                        ..ProtectOptions::default()
                    }),
                    inputs: vec![InputDoc::new(&src)],
                    output_dir: Some(out_dir.clone()),
                    naming_pattern: pattern(),
                },
                &CancellationToken::new(),
                &NoProgress,
            )
            .unwrap();

        let locked_input = InputDoc {
            path: protected[0].path.clone(),
            password: Some(Password::new("pass123")),
            page_count: None,
        };
        let unlocked = rt
            .run_unit(
                &UnitRequest {
                    tool: ToolId::Unlock,
                    options: ToolOptions::Unlock(UnlockOptions::default()),
                    inputs: vec![locked_input],
                    output_dir: Some(out_dir),
                    naming_pattern: pattern(),
                },
                &CancellationToken::new(),
                &NoProgress,
            )
            .unwrap();
        assert_eq!(unlocked[0].pages, Some(4));
    }

    #[test]
    fn phase3_phase5_parity_tools_and_canvas_json_payloads_work() {
        let dir = tempdir().unwrap();
        let rt = runtime(&dir.path().join("tmp"));
        let src = dir.path().join("sample.pdf");
        std::fs::write(
            &src,
            test_support::pdfs::pdf_with_texts(&["Confidential Clause One", "Appendix Page Two"]),
        )
        .unwrap();
        let out_dir = dir.path().join("stage");

        // Annotate payload identical to Flutter CanvasEditorScreen JSON structure
        let annotate_req: UnitRequest = serde_json::from_value(serde_json::json!({
            "tool": "annotate",
            "options": {
                "tool": "annotate",
                "annotations": [
                    {
                        "kind": "freehand",
                        "page": 1,
                        "strokes": [[
                            {"x": 0.1, "y": 0.2},
                            {"x": 0.4, "y": 0.3}
                        ]],
                        "color": "#B71F37",
                        "width_pt": 2.5
                    },
                    {
                        "kind": "highlight",
                        "page": 1,
                        "regions": [
                            {"x": 0.1, "y": 0.1, "width": 0.5, "height": 0.08}
                        ],
                        "color": "#FFEB3B"
                    },
                    {
                        "kind": "note",
                        "page": 1,
                        "at": {"x": 0.25, "y": 0.45},
                        "text": "Verified on Android",
                        "color": "#FFD54F"
                    }
                ]
            },
            "inputs": [{"path": src, "password": null, "page_count": 2}],
            "output_dir": out_dir,
            "naming_pattern": "{filename} ({tool})"
        }))
        .unwrap();
        let annotated = rt
            .run_unit(&annotate_req, &CancellationToken::new(), &NoProgress)
            .unwrap();
        assert_eq!(annotated[0].pages, Some(2));

        // Redact payload identical to Flutter CanvasEditorScreen redaction mode
        let redact_req: UnitRequest = serde_json::from_value(serde_json::json!({
            "tool": "redact",
            "options": {
                "tool": "redact",
                "areas": [
                    {
                        "page": 1,
                        "region": {"x": 0.05, "y": 0.05, "width": 0.8, "height": 0.25}
                    }
                ],
                "fill_color": "#000000",
                "strip_metadata": true
            },
            "inputs": [{"path": src, "password": null, "page_count": 2}],
            "output_dir": out_dir,
            "naming_pattern": "{filename} ({tool})"
        }))
        .unwrap();
        let redacted = rt
            .run_unit(&redact_req, &CancellationToken::new(), &NoProgress)
            .unwrap();
        assert_eq!(redacted[0].pages, Some(2));

        // Extended exports: Word (.docx), Markdown (.md), HTML (.html), Text (.txt)
        for (tool_id, expected_ext) in [
            ("pdf-to-word", "docx"),
            ("pdf-to-markdown", "md"),
            ("pdf-to-html", "html"),
            ("pdf-to-text", "txt"),
        ] {
            let req: UnitRequest = serde_json::from_value(serde_json::json!({
                "tool": tool_id,
                "options": {"tool": tool_id},
                "inputs": [{"path": src, "password": null, "page_count": 2}],
                "output_dir": out_dir,
                "naming_pattern": "{filename} ({tool})"
            }))
            .unwrap();
            let outs = rt
                .run_unit(&req, &CancellationToken::new(), &NoProgress)
                .unwrap();
            assert!(!outs.is_empty(), "{tool_id} produced empty output");
            assert_eq!(
                outs[0].path.extension().and_then(|e| e.to_str()),
                Some(expected_ext),
                "{tool_id} extension mismatch"
            );
            assert!(outs[0].bytes > 0, "{tool_id} produced zero bytes");
        }
    }

    #[test]
    fn isolated_vfs_compress_grayscale_and_redact_roundtrip() {
        let vfs = crate::vfs_isolated::IsolatedVfs::global().unwrap();
        let (sid, in_dir, tmp_dir, out_dir) = vfs.new_session_dirs();
        let rt = runtime(&tmp_dir);
        let src = in_dir.join("input.pdf");
        vfs.mount_bytes(
            &src,
            test_support::pdfs::pdf_with_texts(&["Isolated Compress"]),
        )
        .unwrap();

        let compressed = rt
            .run_unit(
                &UnitRequest {
                    tool: ToolId::Compress,
                    options: ToolOptions::Compress(CompressOptions::default()),
                    inputs: vec![InputDoc::new(&src)],
                    output_dir: Some(out_dir.clone()),
                    naming_pattern: pattern(),
                },
                &CancellationToken::new(),
                &NoProgress,
            )
            .unwrap();
        assert_eq!(compressed[0].pages, Some(1));
        assert!(
            vfs.take_bytes(&compressed[0].path)
                .unwrap()
                .starts_with(b"%PDF-")
        );

        let redact_req: UnitRequest = serde_json::from_value(serde_json::json!({
            "tool": "redact",
            "options": {
                "tool": "redact",
                "areas": [
                    {
                        "page": 1,
                        "region": {"x": 0.1, "y": 0.1, "width": 0.6, "height": 0.2}
                    }
                ],
                "fill_color": "#000000",
                "strip_metadata": true
            },
            "inputs": [{"path": src, "password": null, "page_count": 1}],
            "output_dir": out_dir,
            "naming_pattern": "{filename} ({tool})"
        }))
        .unwrap();
        let redacted = rt
            .run_unit(&redact_req, &CancellationToken::new(), &NoProgress)
            .unwrap();
        assert_eq!(redacted[0].pages, Some(1));
        assert!(
            vfs.take_bytes(&redacted[0].path)
                .unwrap()
                .starts_with(b"%PDF-")
        );
        vfs.clear_session(sid);
    }
}
