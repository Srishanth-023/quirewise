//! Pure-Rust PDF encryption, decryption and stream/object-stream repacking via `lopdf`.

use application::ports::{PackageOptions, PdfPackager, PdfSecurity};
use application::{AppError, Password};
use domain::ErrorCode;
use domain::secret::Secret;
use domain::tools::secure::{Cipher, Permissions as DomainPermissions, ProtectPlan};
use lopdf::encryption::crypt_filters::{Aes128CryptFilter, Aes256CryptFilter, CryptFilter};
use lopdf::{
    Document, EncryptionState, EncryptionVersion, Object, Permissions as PdfPermissions,
    SaveOptions, StringFormat,
};
use std::collections::BTreeMap;
use std::io::{BufWriter, Write};
use std::path::Path;
use std::sync::Arc;

use crate::{LopdfStructure, damaged, encryption, save_doc};

/// Pure-Rust [`PdfSecurity`] backed by `lopdf` (AES-128 and PDF 2.0 AES-256).
#[derive(Debug, Clone, Copy, Default)]
pub struct LopdfSecurity;

/// Pure-Rust [`PdfPackager`] backed by `lopdf` (Flate compression and object/xref streams).
///
/// Linearization (Fast Web View) is not supported without qpdf and returns
/// `ErrorCode::ComponentMissing` so tools report honest availability instead of silently skipping
/// linearization.
#[derive(Debug, Clone, Copy, Default)]
pub struct LopdfPackager;

fn load_decrypted(source: &Path, password: Option<&Password>) -> Result<Document, AppError> {
    let mut doc = LopdfStructure::load(source, password)?;
    if doc.is_encrypted() {
        let attempt = password.map_or("", Password::expose);
        doc.decrypt(attempt).map_err(|err| match err {
            lopdf::Error::InvalidPassword | lopdf::Error::Decryption(_) => {
                if password.is_some() {
                    AppError::new(
                        ErrorCode::PdfWrongPassword,
                        "The password is not correct. Check it and try again.",
                    )
                } else {
                    AppError::new(
                        ErrorCode::PdfEncrypted,
                        "This file is password protected. Enter the password to open it.",
                    )
                }
            }
            _ => damaged(),
        })?;
    }
    Ok(doc)
}

fn ensure_file_id(doc: &mut Document) -> Result<(), AppError> {
    let has_valid_id = matches!(
        doc.trailer.get(b"ID"),
        Ok(Object::Array(items)) if !items.is_empty()
    );
    if !has_valid_id {
        let mut id = [0u8; 16];
        getrandom::fill(&mut id)
            .map_err(|_| AppError::internal("generating a document identifier"))?;
        let part = Object::String(id.to_vec(), StringFormat::Hexadecimal);
        doc.trailer
            .set("ID", Object::Array(vec![part.clone(), part]));
    }
    Ok(())
}

fn pdf_permissions(p: DomainPermissions) -> PdfPermissions {
    let mut perms = PdfPermissions::COPYABLE_FOR_ACCESSIBILITY;
    if p.print {
        perms |= PdfPermissions::PRINTABLE | PdfPermissions::PRINTABLE_IN_HIGH_QUALITY;
    }
    if p.copy {
        perms |= PdfPermissions::COPYABLE;
    }
    if p.modify {
        perms |= PdfPermissions::MODIFIABLE;
    }
    if p.annotate {
        perms |= PdfPermissions::ANNOTABLE;
    }
    if p.fill_forms {
        perms |= PdfPermissions::FILLABLE;
    }
    if p.assemble {
        perms |= PdfPermissions::ASSEMBLABLE;
    }
    perms
}

fn apply_encryption(doc: &mut Document, plan: &ProtectPlan) -> Result<(), AppError> {
    ensure_file_id(doc)?;
    let permissions = pdf_permissions(plan.permissions);
    let user_password = plan.user.expose();
    let owner_password = plan.owner.expose();

    let state = match plan.cipher {
        Cipher::Aes128 => {
            if doc.version.as_str() < "1.6" {
                doc.version = "1.6".to_owned();
            }
            let crypt_filters: BTreeMap<Vec<u8>, Arc<dyn CryptFilter>> = BTreeMap::from([(
                b"StdCF".to_vec(),
                Arc::new(Aes128CryptFilter) as Arc<dyn CryptFilter>,
            )]);
            let version = EncryptionVersion::V4 {
                document: doc,
                encrypt_metadata: true,
                crypt_filters,
                stream_filter: b"StdCF".to_vec(),
                string_filter: b"StdCF".to_vec(),
                owner_password,
                user_password,
                permissions,
            };
            EncryptionState::try_from(version)
                .map_err(|_| AppError::internal("preparing document encryption"))?
        }
        Cipher::Aes256 => {
            if doc.version.as_str() < "2.0" {
                doc.version = "2.0".to_owned();
            }
            let mut key = [0u8; 32];
            getrandom::fill(&mut key)
                .map_err(|_| AppError::internal("generating a document encryption key"))?;
            let crypt_filters: BTreeMap<Vec<u8>, Arc<dyn CryptFilter>> = BTreeMap::from([(
                b"StdCF".to_vec(),
                Arc::new(Aes256CryptFilter) as Arc<dyn CryptFilter>,
            )]);
            let version = EncryptionVersion::V5 {
                encrypt_metadata: true,
                crypt_filters,
                file_encryption_key: &key,
                stream_filter: b"StdCF".to_vec(),
                string_filter: b"StdCF".to_vec(),
                owner_password,
                user_password,
                permissions,
            };
            EncryptionState::try_from(version)
                .map_err(|_| AppError::internal("preparing document encryption"))?
        }
    };

    doc.encrypt(&state)
        .map_err(|_| AppError::internal("encrypting the document"))
}

fn save_document(doc: &mut Document, dest: &Path, options: SaveOptions) -> Result<(), AppError> {
    let file = application::vfs::create(dest)
        .map_err(|e| AppError::from_io("write the PDF document", &e))?;
    let mut writer = BufWriter::new(file);
    doc.save_with_options(&mut writer, options)
        .map_err(|e| AppError::from_io("write the PDF document", &e))?;
    let mut inner = writer
        .into_inner()
        .map_err(|e| AppError::from_io("write the PDF document", &e.into_error()))?;
    inner
        .flush()
        .map_err(|e| AppError::from_io("write the PDF document", &e))
}

impl PdfSecurity for LopdfSecurity {
    fn protect(
        &self,
        source: &Path,
        password: Option<&Password>,
        plan: &ProtectPlan,
        dest: &Path,
    ) -> Result<(), AppError> {
        let mut doc = load_decrypted(source, password)?;
        apply_encryption(&mut doc, plan)?;
        save_doc(&mut doc, dest).map_err(|e| AppError::from_io("write the protected document", &e))
    }

    fn unlock(
        &self,
        source: &Path,
        password: Option<&Password>,
        dest: &Path,
    ) -> Result<(), AppError> {
        let mut doc = load_decrypted(source, password)?;
        save_doc(&mut doc, dest).map_err(|e| AppError::from_io("write the unlocked document", &e))
    }
}

impl PdfPackager for LopdfPackager {
    fn package(
        &self,
        source: &Path,
        password: Option<&Password>,
        options: &PackageOptions,
        dest: &Path,
    ) -> Result<(), AppError> {
        if options.linearize {
            return Err(AppError::new(
                ErrorCode::ComponentMissing,
                "Fast Web View (linearization) requires the desktop qpdf engine and is not available here.",
            ));
        }

        let mut doc = load_decrypted(source, password)?;
        doc.compress();

        if let Some(keep) = &options.keep_protection {
            let raw = LopdfStructure::load(&keep.path, None)?;
            let (cipher, permissions) = match encryption::describe(&raw) {
                Some((info, perms)) => (
                    if info.method.contains("128") {
                        Cipher::Aes128
                    } else {
                        Cipher::Aes256
                    },
                    perms.map_or_else(DomainPermissions::default, |p| DomainPermissions {
                        print: p.print,
                        copy: p.copy,
                        modify: p.modify,
                        annotate: p.annotate,
                        fill_forms: p.fill_forms,
                        assemble: p.assemble,
                    }),
                ),
                None => (Cipher::Aes256, DomainPermissions::default()),
            };
            let plan = ProtectPlan {
                user: Secret::new(keep.password.expose()),
                owner: Secret::new(keep.password.expose()),
                cipher,
                permissions,
            };
            apply_encryption(&mut doc, &plan)?;
            save_doc(&mut doc, dest)
                .map_err(|e| AppError::from_io("write the packaged document", &e))
        } else {
            let save_opts = SaveOptions::builder()
                .use_object_streams(options.object_streams)
                .use_xref_streams(options.object_streams)
                .compression_level(9)
                .build();
            save_document(&mut doc, dest, save_opts)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use application::ports::{ProtectionSource, StructureFacts};
    use test_support::minimal_pdf;

    fn write(dir: &tempfile::TempDir, name: &str, bytes: &[u8]) -> std::path::PathBuf {
        let p = dir.path().join(name);
        std::fs::write(&p, bytes).unwrap();
        p
    }

    #[test]
    fn protect_and_unlock_round_trip_with_aes256_and_aes128() {
        let dir = tempfile::tempdir().unwrap();
        let src = write(&dir, "plain.pdf", &minimal_pdf(2));
        for cipher in [Cipher::Aes256, Cipher::Aes128] {
            let enc = dir.path().join(format!("enc-{cipher:?}.pdf"));
            let plan = ProtectPlan {
                user: Secret::new("user-secret"),
                owner: Secret::new("owner-secret"),
                cipher,
                permissions: DomainPermissions {
                    print: false,
                    copy: false,
                    modify: false,
                    annotate: true,
                    fill_forms: true,
                    assemble: false,
                },
            };
            LopdfSecurity.protect(&src, None, &plan, &enc).unwrap();

            let structure = LopdfStructure.structure(&enc, None).unwrap();
            let info = structure.encryption.expect("encryption metadata present");
            let expected_bits = match cipher {
                Cipher::Aes256 => 256,
                Cipher::Aes128 => 128,
            };
            assert_eq!(info.key_bits, Some(expected_bits));
            let perms = structure.permissions.expect("permissions recorded");
            assert!(!perms.print);
            assert!(!perms.copy);
            assert!(perms.annotate);
            assert!(perms.fill_forms);

            // Missing and wrong passwords fail with explicit catalog error codes.
            let missing_err = LopdfSecurity
                .unlock(&enc, None, &dir.path().join("nope1.pdf"))
                .unwrap_err();
            assert_eq!(missing_err.code, ErrorCode::PdfEncrypted);

            let wrong_err = LopdfSecurity
                .unlock(
                    &enc,
                    Some(&Password::new("wrong")),
                    &dir.path().join("nope2.pdf"),
                )
                .unwrap_err();
            assert_eq!(wrong_err.code, ErrorCode::PdfWrongPassword);

            let unlocked = dir.path().join(format!("dec-{cipher:?}.pdf"));
            LopdfSecurity
                .unlock(&enc, Some(&Password::new("user-secret")), &unlocked)
                .unwrap();
            let reopened = LopdfStructure.structure(&unlocked, None).unwrap();
            assert!(reopened.encryption.is_none());
        }
    }

    #[test]
    fn package_compresses_streams_and_rejects_linearize_honestly() {
        let dir = tempfile::tempdir().unwrap();
        let src = write(&dir, "plain.pdf", &minimal_pdf(3));
        let lin_err = LopdfPackager
            .package(
                &src,
                None,
                &PackageOptions::new(true, true),
                &dir.path().join("lin.pdf"),
            )
            .unwrap_err();
        assert_eq!(lin_err.code, ErrorCode::ComponentMissing);

        let packed = dir.path().join("packed.pdf");
        LopdfPackager
            .package(&src, None, &PackageOptions::new(false, true), &packed)
            .unwrap();
        let report = LopdfStructure.structure(&packed, None).unwrap();
        assert!(report.encryption.is_none());
    }

    #[test]
    fn package_preserves_protection_when_requested() {
        let dir = tempfile::tempdir().unwrap();
        let src = write(&dir, "plain.pdf", &minimal_pdf(2));
        let enc = dir.path().join("enc.pdf");
        let plan = ProtectPlan {
            user: Secret::new("keep-pw"),
            owner: Secret::new("keep-pw-owner"),
            cipher: Cipher::Aes256,
            permissions: DomainPermissions::default(),
        };
        LopdfSecurity.protect(&src, None, &plan, &enc).unwrap();

        let packed = dir.path().join("repacked.pdf");
        let opts = PackageOptions {
            linearize: false,
            object_streams: true,
            keep_protection: Some(ProtectionSource {
                path: enc,
                password: Password::new("keep-pw"),
            }),
        };
        LopdfPackager.package(&src, None, &opts, &packed).unwrap();

        let locked_err = LopdfSecurity
            .unlock(&packed, None, &dir.path().join("fail.pdf"))
            .unwrap_err();
        assert_eq!(locked_err.code, ErrorCode::PdfEncrypted);
        LopdfSecurity
            .unlock(
                &packed,
                Some(&Password::new("keep-pw")),
                &dir.path().join("ok.pdf"),
            )
            .unwrap();
    }
}
