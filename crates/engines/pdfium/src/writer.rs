//! Page copying, rotation and assembly implemented directly with PDFium (`FPDF_ImportPagesByIndex`,
//! `FPDFPage_New`, and `FPDFPage_SetRotation`) so core Organize tools work without spawning an
//! external CLI sidecar.

use application::AppError;
use application::Password;
use application::ports::{AssemblyPlan, PdfWriter, PlannedPage};
use domain::tools::common::RightAngle;
use domain::{DomainError, PageIndex};
use pdfium_render::prelude::*;
use std::path::Path;

use crate::errors::map_error;
use crate::{PdfiumEngine, facts, out_of_range};

fn rotation_degrees(page: &PdfPage<'_>) -> u16 {
    match page.rotation() {
        Ok(PdfPageRenderRotation::Degrees90) => 90,
        Ok(PdfPageRenderRotation::Degrees180) => 180,
        Ok(PdfPageRenderRotation::Degrees270) => 270,
        _ => 0,
    }
}

fn to_pdfium_rotation(degrees: u16) -> PdfPageRenderRotation {
    match degrees.rem_euclid(360) {
        90 => PdfPageRenderRotation::Degrees90,
        180 => PdfPageRenderRotation::Degrees180,
        270 => PdfPageRenderRotation::Degrees270,
        _ => PdfPageRenderRotation::None,
    }
}

fn apply_delta_turns<'a>(
    doc: &PdfDocument<'a>,
    turns: &[(PageIndex, RightAngle)],
) -> Result<(), AppError> {
    let total = u32::try_from(doc.pages().len()).unwrap_or(0);
    for &(page_index, delta) in turns {
        if page_index.get() >= total {
            return Err(out_of_range(page_index));
        }
        if delta == RightAngle::Deg0 {
            continue;
        }
        let idx = PdfPageIndex::try_from(page_index.get()).map_err(|_| out_of_range(page_index))?;
        let mut page = doc.pages().get(idx).map_err(|e| map_error(&e, false))?;
        let next = (rotation_degrees(&page) + delta.degrees()) % 360;
        page.set_rotation(to_pdfium_rotation(next));
    }
    Ok(())
}

fn copy_indices<'a>(
    out: &mut PdfDocument<'a>,
    src: &PdfDocument<'_>,
    indices: &[PdfPageIndex],
    had_password: bool,
) -> Result<(), AppError> {
    let mut i = 0;
    while i < indices.len() {
        let start = indices[i];
        let mut end = start;
        while i + 1 < indices.len() && indices[i + 1] == end + 1 {
            i += 1;
            end = indices[i];
        }
        let dest_idx = out.pages().len();
        out.pages_mut()
            .copy_page_range_from_document(src, start..=end, dest_idx)
            .map_err(|e| map_error(&e, had_password))?;
        i += 1;
    }
    Ok(())
}

impl PdfWriter for PdfiumEngine {
    fn copy_pages(
        &self,
        source: &Path,
        password: Option<&Password>,
        pages: &[PageIndex],
        dest: &Path,
    ) -> Result<(), AppError> {
        if pages.is_empty() {
            return Err(DomainError::option("pages", "select at least one page").into());
        }
        let src = self.open(source, password)?;
        let count = u32::try_from(src.pages().len()).unwrap_or(0);
        let mut indices = Vec::with_capacity(pages.len());
        for &page in pages {
            if page.get() >= count {
                return Err(out_of_range(page));
            }
            indices.push(PdfPageIndex::try_from(page.get()).map_err(|_| out_of_range(page))?);
        }

        let mut out = self
            .pdfium
            .create_new_pdf()
            .map_err(|e| map_error(&e, false))?;
        copy_indices(&mut out, &src, &indices, password.is_some())?;
        PdfiumEngine::save_doc(&out, dest, false)
    }

    fn rotate(
        &self,
        source: &Path,
        password: Option<&Password>,
        turns: &[(PageIndex, RightAngle)],
        dest: &Path,
    ) -> Result<(), AppError> {
        let src = self.open(source, password)?;
        let count = u32::try_from(src.pages().len()).unwrap_or(0);
        for &(page, _) in turns {
            if page.get() >= count {
                return Err(out_of_range(page));
            }
        }

        if password.is_some() || facts::is_encrypted(&src) {
            let mut out = self
                .pdfium
                .create_new_pdf()
                .map_err(|e| map_error(&e, false))?;
            if count > 0 {
                let last = PdfPageIndex::try_from(count - 1)
                    .map_err(|_| AppError::internal("rotating the document"))?;
                out.pages_mut()
                    .copy_page_range_from_document(&src, 0..=last, 0)
                    .map_err(|e| map_error(&e, password.is_some()))?;
            }
            apply_delta_turns(&out, turns)?;
            PdfiumEngine::save_doc(&out, dest, false)
        } else {
            apply_delta_turns(&src, turns)?;
            PdfiumEngine::save_doc(&src, dest, false)
        }
    }

    fn assemble(&self, plan: &AssemblyPlan, _temp_dir: &Path, dest: &Path) -> Result<(), AppError> {
        if plan.pages.is_empty() {
            return Err(DomainError::option("pages", "select at least one page").into());
        }

        let mut sources: Vec<(PdfDocument<'_>, u32)> = Vec::with_capacity(plan.sources.len());
        for src in &plan.sources {
            let doc = self.open(&src.path, src.password.as_ref())?;
            let count = u32::try_from(doc.pages().len()).unwrap_or(0);
            sources.push((doc, count));
        }

        // Validate every referenced page and blank size before constructing the output.
        for page in &plan.pages {
            match *page {
                PlannedPage::Source { source, page, .. } => {
                    let Some((_, count)) = sources.get(source) else {
                        return Err(AppError::internal("assembling the document"));
                    };
                    if page.get() >= *count {
                        return Err(out_of_range(page));
                    }
                }
                PlannedPage::Blank {
                    width_pt,
                    height_pt,
                } => {
                    if !width_pt.is_finite()
                        || !height_pt.is_finite()
                        || width_pt <= 0.0
                        || height_pt <= 0.0
                    {
                        return Err(DomainError::option(
                            "pages",
                            "blank page dimensions must be positive numbers",
                        )
                        .into());
                    }
                }
            }
        }

        let mut out = self
            .pdfium
            .create_new_pdf()
            .map_err(|e| map_error(&e, false))?;

        let mut rotations: Vec<(PageIndex, RightAngle)> = Vec::new();
        let mut cursor = 0usize;
        while cursor < plan.pages.len() {
            match plan.pages[cursor] {
                PlannedPage::Source {
                    source: first_source,
                    ..
                } => {
                    let mut batch: Vec<PdfPageIndex> = Vec::new();
                    while let Some(PlannedPage::Source {
                        source,
                        page,
                        rotate,
                    }) = plan.pages.get(cursor).copied()
                    {
                        if source != first_source {
                            break;
                        }
                        let out_index = u32::try_from(cursor)
                            .map_err(|_| AppError::internal("assembling the document"))?;
                        if rotate != RightAngle::Deg0 {
                            rotations.push((PageIndex::new(out_index), rotate));
                        }
                        let src_index =
                            PdfPageIndex::try_from(page.get()).map_err(|_| out_of_range(page))?;
                        batch.push(src_index);
                        cursor += 1;
                    }
                    copy_indices(
                        &mut out,
                        &sources[first_source].0,
                        &batch,
                        plan.sources[first_source].password.is_some(),
                    )?;
                }
                PlannedPage::Blank {
                    width_pt,
                    height_pt,
                } => {
                    let size = PdfPagePaperSize::Custom(
                        PdfPoints::new(width_pt),
                        PdfPoints::new(height_pt),
                    );
                    out.pages_mut()
                        .create_page_at_end(size)
                        .map_err(|e| map_error(&e, false))?;
                    cursor += 1;
                }
            }
        }

        apply_delta_turns(&out, &rotations)?;
        PdfiumEngine::save_doc(&out, dest, false)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use application::ports::{PdfFacts, PdfReader, SourceDoc, TextExtractor};
    use domain::ErrorCode;
    use test_support::minimal_pdf;

    fn engine() -> PdfiumEngine {
        PdfiumEngine::load(&test_support::pdfium_dir()).unwrap()
    }

    fn write(dir: &tempfile::TempDir, name: &str, bytes: &[u8]) -> std::path::PathBuf {
        let p = dir.path().join(name);
        std::fs::write(&p, bytes).unwrap();
        p
    }

    #[test]
    fn copy_pages_reorders_and_duplicates_cleanly() {
        let dir = tempfile::tempdir().unwrap();
        let src = write(
            &dir,
            "a.pdf",
            &test_support::pdfs::pdf_with_texts(&["One", "Two", "Three", "Four"]),
        );
        let dest = dir.path().join("copied.pdf");
        engine()
            .copy_pages(
                &src,
                None,
                &[PageIndex::new(3), PageIndex::new(0), PageIndex::new(3)],
                &dest,
            )
            .unwrap();
        let info = engine().open_info(&dest, None).unwrap();
        assert_eq!(info.page_count, 3);
        assert!(
            engine()
                .page_text(&dest, None, PageIndex::new(0))
                .unwrap()
                .contains("Four")
        );
        assert!(
            engine()
                .page_text(&dest, None, PageIndex::new(1))
                .unwrap()
                .contains("One")
        );
        assert!(
            engine()
                .page_text(&dest, None, PageIndex::new(2))
                .unwrap()
                .contains("Four")
        );
    }

    #[test]
    fn copy_pages_rejects_empty_and_out_of_bounds() {
        let dir = tempfile::tempdir().unwrap();
        let src = write(&dir, "a.pdf", &minimal_pdf(2));
        let empty = engine().copy_pages(&src, None, &[], &dir.path().join("o.pdf"));
        assert_eq!(empty.unwrap_err().code, ErrorCode::OptionInvalid);

        let oob = engine().copy_pages(&src, None, &[PageIndex::new(2)], &dir.path().join("o2.pdf"));
        assert_eq!(oob.unwrap_err().code, ErrorCode::RangeOutOfBounds);
    }

    #[test]
    fn rotate_accumulates_delta_turns_and_supports_encrypted_inputs() {
        let dir = tempfile::tempdir().unwrap();
        let plain = write(
            &dir,
            "rot.pdf",
            &test_support::pdfs::pdf_with_geometry(&[(300, 400, 0), (300, 400, 90)]),
        );
        let dest = dir.path().join("turned.pdf");
        engine()
            .rotate(
                &plain,
                None,
                &[
                    (PageIndex::new(0), RightAngle::Deg90),
                    (PageIndex::new(1), RightAngle::Deg90),
                ],
                &dest,
            )
            .unwrap();
        let facts = engine().facts(&dest, None).unwrap();
        assert_eq!(facts.pages[0].rotation, 90);
        assert_eq!(facts.pages[1].rotation, 180);

        let locked = dir.path().join("locked.pdf");
        test_support::encrypt_pdf(&plain, &locked, "open");
        let unlocked_rot = dir.path().join("unlocked-rot.pdf");
        engine()
            .rotate(
                &locked,
                Some(&Password::new("open")),
                &[(PageIndex::new(0), RightAngle::Deg180)],
                &unlocked_rot,
            )
            .unwrap();
        let unlocked_info = engine().open_info(&unlocked_rot, None).unwrap();
        assert!(!unlocked_info.encrypted);
        let unlocked_facts = engine().facts(&unlocked_rot, None).unwrap();
        assert_eq!(unlocked_facts.pages[0].rotation, 180);
        assert_eq!(unlocked_facts.pages[1].rotation, 90);
    }

    #[test]
    fn assemble_interleaves_blanks_rotations_and_passwords() {
        let dir = tempfile::tempdir().unwrap();
        let plain_a = write(
            &dir,
            "a.pdf",
            &test_support::pdfs::pdf_with_texts(&["A1", "A2"]),
        );
        let locked_a = dir.path().join("a-locked.pdf");
        test_support::encrypt_pdf(&plain_a, &locked_a, "secret");
        let b = write(&dir, "b.pdf", &test_support::pdfs::pdf_with_texts(&["B1"]));
        let dest = dir.path().join("merged.pdf");
        let plan = AssemblyPlan {
            sources: vec![
                SourceDoc {
                    path: locked_a,
                    password: Some(Password::new("secret")),
                },
                SourceDoc {
                    path: b,
                    password: None,
                },
            ],
            pages: vec![
                PlannedPage::Source {
                    source: 0,
                    page: PageIndex::new(1),
                    rotate: RightAngle::Deg90,
                },
                PlannedPage::Blank {
                    width_pt: 200.0,
                    height_pt: 300.0,
                },
                PlannedPage::Source {
                    source: 1,
                    page: PageIndex::new(0),
                    rotate: RightAngle::Deg0,
                },
            ],
        };
        engine().assemble(&plan, dir.path(), &dest).unwrap();
        let facts = engine().facts(&dest, None).unwrap();
        assert_eq!(facts.pages.len(), 3);
        assert_eq!(facts.pages[0].rotation, 90);
        assert_eq!(
            (
                facts.pages[1].width_pt.round(),
                facts.pages[1].height_pt.round()
            ),
            (200.0, 300.0)
        );
        assert!(
            engine()
                .page_text(&dest, None, PageIndex::new(0))
                .unwrap()
                .contains("A2")
        );
        assert!(
            engine()
                .page_text(&dest, None, PageIndex::new(2))
                .unwrap()
                .contains("B1")
        );
    }
}
