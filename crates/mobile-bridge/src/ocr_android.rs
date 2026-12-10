//! On-device Android OCR adapter wired through `IPdfWorkerHost.recognizePng` (ML Kit).

use application::AppError;
use application::CancellationToken;
use application::ports::{OcrEngine, OcrWord, RenderedImage};
use domain::{Dpi, ErrorCode};
use serde::Deserialize;
use std::cell::RefCell;
use std::path::Path;

pub(crate) type SafeOcrCallback =
    std::sync::Arc<dyn Fn(&[u8]) -> Result<String, AppError> + Send + Sync>;

thread_local! {
    static OCR_CB: RefCell<Option<SafeOcrCallback>> = const { RefCell::new(None) };
}

/// Guard that clears the thread-local OCR callback on drop.
#[cfg_attr(not(any(target_os = "android", test)), allow(dead_code))]
pub(crate) struct OcrHostGuard {
    prev: Option<SafeOcrCallback>,
}

impl Drop for OcrHostGuard {
    fn drop(&mut self) {
        let prev = self.prev.take();
        OCR_CB.with(|cell| {
            *cell.borrow_mut() = prev;
        });
    }
}

/// Installs `cb` for the current thread until the returned guard is dropped.
#[cfg_attr(not(any(target_os = "android", test)), allow(dead_code))]
pub(crate) fn install_ocr_host(cb: SafeOcrCallback) -> OcrHostGuard {
    let prev = OCR_CB.with(|cell| cell.borrow_mut().replace(cb));
    OcrHostGuard { prev }
}

#[derive(Deserialize)]
struct HostOcrWord {
    text: String,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
}

#[derive(Deserialize)]
struct HostOcrResponse {
    ok: bool,
    #[serde(default)]
    text: String,
    #[serde(default)]
    words: Vec<HostOcrWord>,
    #[serde(default)]
    error: Option<String>,
}

/// [`OcrEngine`] backed by the Android host process's bundled on-device ML Kit recognizer.
#[derive(Debug, Clone, Default)]
pub struct AndroidOcrEngine;

impl AndroidOcrEngine {
    fn invoke_host(&self, image: &RenderedImage) -> Result<HostOcrResponse, AppError> {
        let png = quirewise_engine_raster::encode_rgb_png(image)?;
        let cb = OCR_CB.with(|cell| cell.borrow().clone()).ok_or_else(|| {
            AppError::new(
                ErrorCode::ComponentMissing,
                "On-device Android OCR host is not bound for this request.",
            )
        })?;
        let raw = cb(&png)?;
        let parsed: HostOcrResponse = serde_json::from_str(&raw)
            .map_err(|_| AppError::internal("decoding Android OCR result"))?;
        if !parsed.ok {
            return Err(AppError::new(
                ErrorCode::Internal,
                parsed
                    .error
                    .as_deref()
                    .unwrap_or("Android on-device OCR failed."),
            ));
        }
        Ok(parsed)
    }
}

impl OcrEngine for AndroidOcrEngine {
    fn is_available(&self) -> bool {
        cfg!(target_os = "android") || OCR_CB.with(|cell| cell.borrow().is_some())
    }

    fn languages(&self) -> Result<Vec<String>, AppError> {
        Ok(vec!["eng".to_owned()])
    }

    fn recognize(
        &self,
        image: &RenderedImage,
        _languages: &[String],
        _dpi: Dpi,
        _scratch: &Path,
        cancel: &CancellationToken,
    ) -> Result<String, AppError> {
        cancel.check()?;
        let resp = self.invoke_host(image)?;
        Ok(resp.text)
    }

    fn words(
        &self,
        image: &RenderedImage,
        _languages: &[String],
        _dpi: Dpi,
        _scratch: &Path,
        cancel: &CancellationToken,
    ) -> Result<Vec<OcrWord>, AppError> {
        cancel.check()?;
        let resp = self.invoke_host(image)?;
        Ok(resp
            .words
            .into_iter()
            .enumerate()
            .filter(|(_, w)| !w.text.trim().is_empty() && w.w > 0.0 && w.h > 0.0)
            .map(|(i, w)| OcrWord {
                text: w.text,
                left: w.x,
                top: w.y,
                width: w.w,
                height: w.h,
                line: i as u32,
                // ML Kit reports no usable per-word confidence here; leave it unknown.
                confidence: None,
            })
            .collect())
    }

    fn text_layer(
        &self,
        image: &RenderedImage,
        languages: &[String],
        dpi: Dpi,
        _scratch: &Path,
        dest: &Path,
        cancel: &CancellationToken,
    ) -> Result<(), AppError> {
        let words = self.words(image, languages, dpi, _scratch, cancel)?;
        quirewise_engine_lopdf_ops::write_invisible_text_page(
            image.width,
            image.height,
            dpi.get(),
            &words,
            dest,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;
    use tempfile::tempdir;

    #[test]
    fn android_ocr_engine_produces_text_and_searchable_pdf_layer() {
        let _guard = install_ocr_host(Arc::new(|png| {
            assert_eq!(&png[..4], b"\x89PNG");
            Ok(serde_json::json!({
                "ok": true,
                "text": "Invoice Total",
                "words": [
                    { "text": "Invoice", "x": 10.0, "y": 20.0, "w": 80.0, "h": 24.0 },
                    { "text": "Total", "x": 100.0, "y": 20.0, "w": 60.0, "h": 24.0 }
                ]
            })
            .to_string())
        }));

        let engine = AndroidOcrEngine;
        assert!(engine.is_available());
        assert_eq!(engine.languages().unwrap(), vec!["eng"]);

        let img = RenderedImage {
            width: 200,
            height: 100,
            rgba: vec![255; 200 * 100 * 4],
        };
        let dir = tempdir().unwrap();
        let layer_pdf = dir.path().join("layer.pdf");
        let text = engine
            .recognize(
                &img,
                &["eng".into()],
                Dpi::new(150).unwrap(),
                dir.path(),
                &CancellationToken::new(),
            )
            .unwrap();
        assert_eq!(text, "Invoice Total");

        engine
            .text_layer(
                &img,
                &["eng".into()],
                Dpi::new(150).unwrap(),
                dir.path(),
                &layer_pdf,
                &CancellationToken::new(),
            )
            .unwrap();
        assert!(layer_pdf.is_file());
        let bytes = std::fs::read(&layer_pdf).unwrap();
        assert!(bytes.starts_with(b"%PDF-"));
    }

    #[test]
    fn regression_android_ocr_does_not_invent_confidence() {
        let _guard = install_ocr_host(Arc::new(|_| {
            Ok(serde_json::json!({
                "ok": true,
                "text": "Total",
                "words": [{ "text": "Total", "x": 1.0, "y": 2.0, "w": 30.0, "h": 10.0 }]
            })
            .to_string())
        }));
        let img = RenderedImage {
            width: 50,
            height: 50,
            rgba: vec![255; 50 * 50 * 4],
        };
        let dir = tempdir().unwrap();
        let words = AndroidOcrEngine
            .words(
                &img,
                &["eng".into()],
                Dpi::new(150).unwrap(),
                dir.path(),
                &CancellationToken::new(),
            )
            .unwrap();
        assert_eq!(words.len(), 1);
        assert_eq!(words[0].confidence, None);
    }
}
