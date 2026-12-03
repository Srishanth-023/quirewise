//! Honest capability reporting for every `ToolId` on Quirewise Android.
//!
//! No desktop-only or unbundled capability is ever masked behind a placeholder or silent fallback.

use domain::ToolId;
use serde::{Deserialize, Serialize};

/// Whether a tool can execute right now on Android, requires an optional local model/data pack,
/// or is permanently desktop-only.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum AndroidAvailabilityKind {
    /// Ready offline right now on Android using bundled Rust/PDFium engines.
    Available,
    /// Requires a downloadable non-executable local data pack (OCR tessdata or AI GGUF model).
    OnDemand,
    /// Available only on Quirewise Desktop (Windows Office COM / LibreOffice / veraPDF / qpdf CLI).
    DesktopOnly,
}

/// Availability metadata sent to the Flutter tool catalog UI alongside `ToolDescriptor`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ToolAvailability {
    /// Stable tool identifier.
    pub id: ToolId,
    /// Runtime readiness on this Android build.
    pub status: AndroidAvailabilityKind,
    /// Clear user-facing explanation when the tool is not immediately runnable.
    pub reason: Option<String>,
    /// Optional component identifier when `status == OnDemand`.
    pub component_id: Option<String>,
}

impl ToolAvailability {
    fn available(id: ToolId) -> Self {
        Self {
            id,
            status: AndroidAvailabilityKind::Available,
            reason: None,
            component_id: None,
        }
    }

    fn on_demand(id: ToolId, component_id: &str, reason: &str) -> Self {
        Self {
            id,
            status: AndroidAvailabilityKind::OnDemand,
            reason: Some(reason.to_owned()),
            component_id: Some(component_id.to_owned()),
        }
    }

    fn desktop_only(id: ToolId, reason: &str) -> Self {
        Self {
            id,
            status: AndroidAvailabilityKind::DesktopOnly,
            reason: Some(reason.to_owned()),
            component_id: None,
        }
    }
}

/// Returns honest Android availability metadata for a single `ToolId`.
pub fn availability_for(id: ToolId) -> ToolAvailability {
    match id {
        ToolId::Merge
        | ToolId::AlternateMix
        | ToolId::Organize
        | ToolId::SplitRanges
        | ToolId::SplitEveryN
        | ToolId::ExtractPages
        | ToolId::RemovePages
        | ToolId::SplitByBookmarks
        | ToolId::SplitInHalf
        | ToolId::SplitBySize
        | ToolId::SplitByText
        | ToolId::Rotate
        | ToolId::InsertPages
        | ToolId::Compress
        | ToolId::Repair
        | ToolId::RemoveAnnotations
        | ToolId::Flatten
        | ToolId::EditMetadata
        | ToolId::Protect
        | ToolId::Unlock
        | ToolId::Sanitize
        | ToolId::PageNumbers
        | ToolId::HeaderFooter
        | ToolId::Bates
        | ToolId::Watermark
        | ToolId::Crop
        | ToolId::Resize
        | ToolId::Flip
        | ToolId::NUp
        | ToolId::Grayscale
        | ToolId::Bookmarks
        | ToolId::RenameByContent
        | ToolId::Attachments
        | ToolId::PageLabels
        | ToolId::DigitalSign
        | ToolId::VerifySignatures
        | ToolId::Compare
        | ToolId::Redact
        | ToolId::EditPdf
        | ToolId::Annotate
        | ToolId::FillSign
        | ToolId::SignPdf
        | ToolId::CreateForms
        | ToolId::PdfToWord
        | ToolId::PdfToPowerpoint
        | ToolId::PdfToExcel
        | ToolId::PdfToMarkdown
        | ToolId::PdfToHtml
        | ToolId::Deskew
        | ToolId::ScanToPdf
        | ToolId::ImagesToPdf
        | ToolId::PdfToImages
        | ToolId::ExtractImages
        | ToolId::PdfToText
        | ToolId::TiffToPdf
        | ToolId::PdfToTiff => ToolAvailability::available(id),

        ToolId::Ocr => ToolAvailability::on_demand(
            id,
            "tessdata-eng",
            "On-device OCR activates after downloading verified language data in Settings.",
        ),
        ToolId::SmartSplit | ToolId::AiSummarizer | ToolId::TranslatePdf => {
            ToolAvailability::on_demand(
                id,
                "local-llm-gguf",
                "Local AI requires an optional GGUF language model installed locally on your device.",
            )
        }
        ToolId::HtmlToPdf => ToolAvailability::available(id),

        ToolId::Linearize => ToolAvailability::desktop_only(
            id,
            "Fast Web View linearization requires the desktop qpdf sidecar.",
        ),
        ToolId::PdfToPdfa | ToolId::ValidatePdfa | ToolId::CheckPdfua => {
            ToolAvailability::desktop_only(
                id,
                "ISO PDF/A and PDF/UA conformance validation and Ghostscript conversion run on Quirewise Desktop.",
            )
        }
        ToolId::WordToPdf | ToolId::PowerpointToPdf | ToolId::ExcelToPdf => {
            ToolAvailability::desktop_only(
                id,
                "Converting Word, PowerPoint, and Excel files to PDF requires LibreOffice or Microsoft Office on Desktop.",
            )
        }
    }
}

/// Returns availability metadata for every `ToolId` defined in the domain crate.
pub fn describe_all_tools() -> Vec<ToolAvailability> {
    ToolId::ALL.iter().copied().map(availability_for).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn covers_every_tool_without_gaps() {
        let all = describe_all_tools();
        assert_eq!(all.len(), ToolId::ALL.len());
        assert_eq!(all.len(), 68);
        let available = all
            .iter()
            .filter(|t| t.status == AndroidAvailabilityKind::Available)
            .count();
        let on_demand = all
            .iter()
            .filter(|t| t.status == AndroidAvailabilityKind::OnDemand)
            .count();
        let desktop_only = all
            .iter()
            .filter(|t| t.status == AndroidAvailabilityKind::DesktopOnly)
            .count();
        assert_eq!(available, 57);
        assert_eq!(on_demand, 4);
        assert_eq!(desktop_only, 7);
        assert_eq!(available + on_demand + desktop_only, 68);
        assert_eq!(
            all.iter()
                .find(|t| t.id == ToolId::Linearize)
                .unwrap()
                .status,
            AndroidAvailabilityKind::DesktopOnly
        );
        assert_eq!(
            all.iter().find(|t| t.id == ToolId::Merge).unwrap().status,
            AndroidAvailabilityKind::Available
        );
    }
}
