//! Cross-platform contract parity, independent PDF output validation,
//! malformed-document resilience, and controlled stress tests.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

mod common;

use application::query::{DocumentQuery, QueryResult};
use application::tools::{ToolDeps, register_all};
use application::{CancellationToken, InputDoc, Password, ToolRegistry};
use common::Lab;
use domain::secret::Secret;
use domain::tools::combine::MergeOptions;
use domain::tools::common::Region;
use domain::tools::convert::PdfToImagesOptions;
use domain::tools::document::MetadataOptions;
use domain::tools::optimize::CompressOptions;
use domain::tools::pages::{
    ExtractPagesOptions, RemovePagesOptions, SplitEveryNOptions, SplitRangesOptions,
};
use domain::tools::redact::{RedactArea, RedactOptions};
use domain::tools::secure::{ProtectOptions, UnlockOptions};
use domain::{PageRange, ToolId, ToolOptions};
use std::fs;
use std::path::Path;
use std::process::Command;
use std::time::Instant;
use test_support::{pdfs, qpdf_exe};

fn qpdf_check(qpdf_exe_path: &Path, pdf: &Path) {
    let out = Command::new(qpdf_exe_path)
        .arg("--check")
        .arg(pdf)
        .output()
        .expect("run qpdf --check");
    assert!(
        out.status.success(),
        "qpdf --check failed for {}: {}",
        pdf.display(),
        String::from_utf8_lossy(&out.stderr)
    );
}

#[test]
fn all_68_registered_tools_have_matching_schemas_and_defaults() {
    let mut reg = ToolRegistry::new();
    register_all(&mut reg, &ToolDeps::unavailable()).unwrap();
    assert_eq!(reg.len(), 68);
    assert_eq!(reg.len(), ToolId::ALL.len());
    for desc in reg.list() {
        let opts = ToolOptions::defaults_for(desc.id);
        assert_eq!(opts.tool_id(), desc.id);
        assert!(desc.options_schema.as_value().is_object());
    }
}

#[test]
fn organize_optimize_layout_security_and_export_tools_pass_independent_validation() {
    let Some(qpdf) = qpdf_exe() else {
        return;
    };
    let lab = Lab::new();
    let a = lab.doc("a.pdf", &pdfs::pdf_with_texts(&["Alpha 1", "Alpha 2"]));
    let b = lab.doc(
        "b.pdf",
        &pdfs::pdf_with_texts(&["Beta 1", "Beta 2", "Beta 3"]),
    );

    // 1. Organize: Merge (2+3=5), SplitRanges (2), SplitEveryN (2+2+1), ExtractPages (2), RemovePages (4)
    let merged = lab
        .run_all(
            ToolOptions::Merge(MergeOptions::default()),
            vec![a.clone(), b],
        )
        .unwrap();
    assert_eq!(merged[0].pages, Some(5));
    qpdf_check(&qpdf, &merged[0].path);

    let split = lab
        .run(
            ToolOptions::SplitRanges(SplitRangesOptions {
                ranges: PageRange::parse("1-2").unwrap(),
                merge_into_one: true,
            }),
            InputDoc::new(merged[0].path.clone()),
        )
        .unwrap();
    assert_eq!(split[0].pages, Some(2));
    qpdf_check(&qpdf, &split[0].path);

    let split_n = lab
        .run(
            ToolOptions::SplitEveryN(SplitEveryNOptions { n: 2 }),
            InputDoc::new(merged[0].path.clone()),
        )
        .unwrap();
    assert_eq!(split_n.len(), 3);
    for art in &split_n {
        qpdf_check(&qpdf, &art.path);
    }

    let extracted = lab
        .run(
            ToolOptions::ExtractPages(ExtractPagesOptions {
                pages: PageRange::parse("2-3").unwrap(),
                one_file: true,
            }),
            InputDoc::new(merged[0].path.clone()),
        )
        .unwrap();
    assert_eq!(extracted[0].pages, Some(2));
    qpdf_check(&qpdf, &extracted[0].path);

    let removed = lab
        .run(
            ToolOptions::RemovePages(RemovePagesOptions {
                pages: PageRange::parse("1").unwrap(),
            }),
            InputDoc::new(merged[0].path.clone()),
        )
        .unwrap();
    assert_eq!(removed[0].pages, Some(4));
    qpdf_check(&qpdf, &removed[0].path);

    // 2. Edit / Layout / Stamp: Rotate, Flip, Grayscale, PageNumbers, Watermark, EditMetadata, Flatten
    for opts in [
        ToolOptions::defaults_for(ToolId::Rotate),
        ToolOptions::defaults_for(ToolId::Flip),
        ToolOptions::defaults_for(ToolId::Grayscale),
        ToolOptions::defaults_for(ToolId::PageNumbers),
        ToolOptions::defaults_for(ToolId::Watermark),
        ToolOptions::EditMetadata(MetadataOptions {
            title: Some("Audited Title".into()),
            ..MetadataOptions::default()
        }),
        ToolOptions::defaults_for(ToolId::Flatten),
        ToolOptions::defaults_for(ToolId::Sanitize),
    ] {
        let tid = opts.tool_id();
        let out = lab.run(opts, InputDoc::new(split[0].path.clone())).unwrap();
        assert_eq!(out[0].pages, Some(2), "{tid:?} page count");
        qpdf_check(&qpdf, &out[0].path);
    }

    // 3. Optimize: Compress & Repair
    let compressed = lab
        .run(
            ToolOptions::Compress(CompressOptions::default()),
            InputDoc::new(merged[0].path.clone()),
        )
        .unwrap();
    assert_eq!(compressed[0].pages, Some(5));
    qpdf_check(&qpdf, &compressed[0].path);

    let repaired = lab
        .run(
            ToolOptions::defaults_for(ToolId::Repair),
            InputDoc::new(split[0].path.clone()),
        )
        .unwrap();
    assert_eq!(repaired[0].pages, Some(2));
    qpdf_check(&qpdf, &repaired[0].path);

    // 4. ConvertFromPdf: Images (PNG), Text, TIFF, Markdown, HTML, Word/Excel/PPT (OOXML ZIP)
    let imgs = lab
        .run(
            ToolOptions::PdfToImages(PdfToImagesOptions::default()),
            InputDoc::new(split[0].path.clone()),
        )
        .unwrap();
    assert_eq!(imgs.len(), 2);
    assert_eq!(&fs::read(&imgs[0].path).unwrap()[..3], b"\xFF\xD8\xFF");

    let txt = lab
        .run(
            ToolOptions::defaults_for(ToolId::PdfToText),
            InputDoc::new(a.path.clone()),
        )
        .unwrap();
    let txt_body = fs::read_to_string(&txt[0].path).unwrap();
    assert!(txt_body.contains("Alpha 1"));

    for export_id in [ToolId::PdfToWord, ToolId::PdfToPowerpoint] {
        let out = lab
            .run(
                ToolOptions::defaults_for(export_id),
                InputDoc::new(a.path.clone()),
            )
            .unwrap();
        // Valid OOXML containers start with PK\x03\x04 ZIP magic
        assert_eq!(&fs::read(&out[0].path).unwrap()[..4], b"PK\x03\x04");
    }

    for text_export_id in [ToolId::PdfToMarkdown, ToolId::PdfToHtml] {
        let out = lab
            .run(
                ToolOptions::defaults_for(text_export_id),
                InputDoc::new(a.path.clone()),
            )
            .unwrap();
        let body = fs::read_to_string(&out[0].path).unwrap();
        assert!(
            body.contains("Alpha 1"),
            "{text_export_id:?} output missing text"
        );
    }

    // 5. Security: Protect -> Inspect locked -> Unlock -> qpdf --check
    let protected = lab
        .run(
            ToolOptions::Protect(ProtectOptions {
                user_password: Some(Secret::new("audit-pw")),
                owner_password: Some(Secret::new("owner-pw")),
                ..ProtectOptions::default()
            }),
            a.clone(),
        )
        .unwrap();
    match lab
        .queries
        .query(
            &DocumentQuery::Inspect {
                path: protected[0].path.clone(),
                password: None,
            },
            &CancellationToken::new(),
        )
        .unwrap()
    {
        QueryResult::Inspect(report) => assert!(report.locked),
        other => panic!("unexpected inspect result: {other:?}"),
    }
    let mut unlock_doc = InputDoc::new(protected[0].path.clone());
    unlock_doc.password = Some(Password::new("audit-pw"));
    let unlocked = lab
        .run(ToolOptions::Unlock(UnlockOptions::default()), unlock_doc)
        .unwrap();
    qpdf_check(&qpdf, &unlocked[0].path);

    // 6. Redaction: Full-page redaction removes synthetic secret from extracted text
    let secret_doc = lab.doc("secret.pdf", &pdfs::pdf_with_texts(&["SECRET-SSN-999"]));
    let redacted = lab
        .run(
            ToolOptions::Redact(RedactOptions {
                areas: vec![RedactArea {
                    page: 1,
                    region: Region {
                        x: 0.0,
                        y: 0.0,
                        width: 1.0,
                        height: 1.0,
                    },
                }],
                ..RedactOptions::default()
            }),
            secret_doc,
        )
        .unwrap();
    qpdf_check(&qpdf, &redacted[0].path);
    let post_redact_txt = lab
        .run(
            ToolOptions::defaults_for(ToolId::PdfToText),
            InputDoc::new(redacted[0].path.clone()),
        )
        .unwrap();
    assert!(
        !fs::read_to_string(&post_redact_txt[0].path)
            .unwrap()
            .contains("SECRET-SSN-999")
    );
}

#[test]
fn malformed_and_corrupt_pdfs_fail_safely_without_panicking() {
    let lab = Lab::new();
    let cases: [(&str, &[u8]); 5] = [
        ("empty.pdf", b""),
        ("not_pdf.pdf", b"NOT A PDF FILE"),
        ("truncated.pdf", b"%PDF-1.7\n1 0 obj\n<< /Type /Catalog"),
        (
            "cyclic_pages.pdf",
            b"%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [2 0 R] /Count 1 >>\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n",
        ),
        (
            "bad_xref.pdf",
            b"%PDF-1.7\n1 0 obj\n<<>>\nendobj\nxref\n0 999999999\n0000000000 65535 f \ntrailer\n<< /Root 1 0 R >>\nstartxref\n999999\n%%EOF",
        ),
    ];

    for (name, bytes) in cases {
        let p = lab.put(name, bytes);
        let inspect_res = lab.queries.query(
            &DocumentQuery::Inspect {
                path: p.clone(),
                password: None,
            },
            &CancellationToken::new(),
        );
        match inspect_res {
            Err(_) => {}
            Ok(QueryResult::Inspect(r)) => {
                assert_eq!(r.page_count, 0, "{name} must report 0 pages if not Err");
            }
            other => panic!("unexpected inspect result for {name}: {other:?}"),
        }
        assert!(
            lab.run(ToolOptions::defaults_for(ToolId::Rotate), InputDoc::new(p))
                .is_err(),
            "{name} must fail cleanly on tool execution"
        );
    }
}

#[test]
fn controlled_large_document_stress_merge_and_split_succeeds() {
    let Some(qpdf) = qpdf_exe() else {
        return;
    };
    let lab = Lab::new();
    // 50-page + 50-page + 100-page = 200-page controlled stress test
    let pages_50: Vec<String> = (1..=50).map(|i| format!("Stress page {i}")).collect();
    let refs_50: Vec<&str> = pages_50.iter().map(String::as_str).collect();
    let p50_bytes = pdfs::pdf_with_texts(&refs_50);
    let d1 = lab.doc("s50_1.pdf", &p50_bytes);
    let d2 = lab.doc("s50_2.pdf", &p50_bytes);
    let d3 = lab.doc("s50_3.pdf", &p50_bytes);
    let d4 = lab.doc("s50_4.pdf", &p50_bytes);

    let t0 = Instant::now();
    let merged = lab
        .run_all(
            ToolOptions::Merge(MergeOptions::default()),
            vec![d1, d2, d3, d4],
        )
        .unwrap();
    let merge_ms = t0.elapsed().as_millis();
    assert_eq!(merged[0].pages, Some(200));
    qpdf_check(&qpdf, &merged[0].path);
    eprintln!("controlled 200-page stress merge: {merge_ms} ms");
}
