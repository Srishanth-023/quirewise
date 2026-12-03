//! Composite output verifier for Android combining PDFium page-count verification and pure-Rust
//! `lopdf` structural verification without requiring an external `qpdf` CLI process.

use application::AppError;
use application::Password;
use application::ports::{PdfReader, PdfVerifier, StructureFacts};
use domain::ErrorCode;
use quirewise_engine_lopdf_ops::LopdfStructure;
use quirewise_engine_pdfium::PdfiumEngine;
use std::path::Path;

/// Verifies newly written PDFs before `FileStore::publish` commits them.
#[derive(Clone, Copy)]
pub struct MobileVerifier {
    pdfium: PdfiumEngine,
}

impl MobileVerifier {
    /// Creates a verifier backed by `pdfium` and `lopdf`.
    pub fn new(pdfium: PdfiumEngine) -> Self {
        Self { pdfium }
    }
}

impl PdfVerifier for MobileVerifier {
    fn verify(
        &self,
        path: &Path,
        password: Option<&Password>,
        expected_pages: Option<u32>,
    ) -> Result<(), AppError> {
        let info = self.pdfium.open_info(path, password).map_err(|_| {
            AppError::new(
                ErrorCode::OutputVerifyFailed,
                "The written PDF could not be opened for verification.",
            )
        })?;
        if let Some(expected) = expected_pages
            && info.page_count != expected
        {
            return Err(AppError::new(
                ErrorCode::OutputVerifyFailed,
                format!(
                    "The written PDF has {} pages instead of the expected {expected}.",
                    info.page_count
                ),
            ));
        }
        LopdfStructure.structure(path, password).map_err(|_| {
            AppError::new(
                ErrorCode::OutputVerifyFailed,
                "The written PDF structure check failed.",
            )
        })?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use application::ports::PdfSecurity;
    use domain::secret::Secret;
    use domain::tools::secure::{Cipher, Permissions, ProtectPlan};
    use quirewise_engine_lopdf_ops::LopdfSecurity;
    use tempfile::tempdir;
    use test_support::{minimal_pdf, pdfium_dir};

    #[test]
    fn verifier_accepts_valid_pdfs_and_rejects_mismatches_or_corruption() {
        let dir = tempdir().unwrap();
        let good = dir.path().join("good.pdf");
        std::fs::write(&good, minimal_pdf(3)).unwrap();
        let verifier = MobileVerifier::new(PdfiumEngine::load(&pdfium_dir()).unwrap());

        assert!(verifier.verify(&good, None, Some(3)).is_ok());
        assert!(verifier.verify(&good, None, None).is_ok());
        assert_eq!(
            verifier.verify(&good, None, Some(2)).unwrap_err().code,
            ErrorCode::OutputVerifyFailed
        );

        let bad = dir.path().join("bad.pdf");
        std::fs::write(&bad, b"%PDF-1.7 truncated").unwrap();
        assert_eq!(
            verifier.verify(&bad, None, None).unwrap_err().code,
            ErrorCode::OutputVerifyFailed
        );

        let locked = dir.path().join("locked.pdf");
        LopdfSecurity
            .protect(
                &good,
                None,
                &ProtectPlan {
                    user: Secret::new("open"),
                    owner: Secret::new("owner"),
                    cipher: Cipher::Aes256,
                    permissions: Permissions::default(),
                },
                &locked,
            )
            .unwrap();
        assert!(
            verifier
                .verify(&locked, Some(&Password::new("open")), Some(3))
                .is_ok()
        );
        assert_eq!(
            verifier.verify(&locked, None, Some(3)).unwrap_err().code,
            ErrorCode::OutputVerifyFailed
        );
    }
}
