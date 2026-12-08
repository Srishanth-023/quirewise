//! Android JNI bindings executed inside the `isolatedProcess="true"` `PdfWorkerService`.
//!
//! Input Binder `ParcelFileDescriptor`s are duplicated safely via `BorrowedFd::try_clone_to_owned`
//! and mounted in `IsolatedVfs` (using zero-copy `pread` for regular seekable files, or bounded
//! buffered reads for streaming pipes). Intermediate scratch buffers and verified output artifacts
//! live exclusively in bounded `IsolatedVfs` memory until copied into App-owned `outputFd` slots
//! provided over Binder.
#![allow(unsafe_code)]

use application::AppError;
use domain::ErrorCode;
use domain::limits::SafetyLimits;
use jni::JNIEnv;
use jni::objects::{JClass, JIntArray, JObject, JObjectArray, JString, JValue};
use jni::sys::jint;
use quirewise_platform_android::{AndroidClock, AndroidFileStore, AndroidLogger};
use serde_json::json;
use std::fs::File;
use std::io::{Read, Write};
use std::os::fd::{BorrowedFd, OwnedFd};
use std::path::Path;
use std::sync::{Arc, OnceLock};

use crate::vfs_isolated::{IsolatedVfs, VIRTUAL_ROOT};
use crate::worker_runtime::WorkerRuntime;

static WORKER: OnceLock<WorkerRuntime> = OnceLock::new();

fn err_json(code: ErrorCode, msg: &str) -> String {
    json!({
        "ok": false,
        "error": {
            "code": code.as_str(),
            "message": msg,
        }
    })
    .to_string()
}

fn ok_json(payload_json: &str) -> String {
    format!(r#"{{"ok":true,"data":{payload_json}}}"#)
}

fn to_jstring<'local>(env: &mut JNIEnv<'local>, s: &str) -> jni::sys::jstring {
    match env.new_string(s) {
        Ok(js) => js.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

fn dup_raw_fd(fd: jint) -> Result<OwnedFd, String> {
    if fd < 0 {
        return Err("invalid negative file descriptor".to_owned());
    }
    // SAFETY: Caller passes an open Binder ParcelFileDescriptor raw fd owned by Java for the
    // duration of this JNI call; `try_clone_to_owned` dups it cleanly without closing Java's fd.
    let borrowed = unsafe { BorrowedFd::borrow_raw(fd) };
    borrowed
        .try_clone_to_owned()
        .map_err(|e| format!("failed to duplicate fd {fd}: {e}"))
}

fn sanitize_virtual_name(raw: &str, fallback: &str) -> String {
    let base = Path::new(raw)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or(fallback);
    let cleaned: String = base
        .chars()
        .map(|c| {
            if c == '/' || c == '\\' || c == '\0' || c.is_control() {
                '_'
            } else {
                c
            }
        })
        .collect();
    if cleaned.is_empty() || cleaned == "." || cleaned == ".." {
        fallback.to_owned()
    } else {
        cleaned
    }
}

fn mount_input_fd(vfs: &IsolatedVfs, vpath: &Path, raw_fd: jint, limit: u64) -> Result<(), String> {
    let owned = dup_raw_fd(raw_fd)?;
    let mut file = File::from(owned);
    if let Ok(meta) = file.metadata()
        && meta.is_file()
        && meta.len() > 0
    {
        if meta.len() > limit {
            return Err(format!("input exceeded safety limit of {limit} bytes"));
        }
        return vfs
            .mount_readonly_file(vpath, file)
            .map_err(|e| format!("failed to mount input descriptor: {e}"));
    }

    let mut bytes = Vec::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file
            .read(&mut buf)
            .map_err(|e| format!("failed reading input stream: {e}"))?;
        if n == 0 {
            break;
        }
        if (bytes.len() as u64).saturating_add(n as u64) > limit {
            return Err(format!("input exceeded safety limit of {limit} bytes"));
        }
        bytes.extend_from_slice(&buf[..n]);
    }
    vfs.mount_bytes(vpath, bytes)
        .map_err(|e| format!("failed to mount input buffer: {e}"))
}

/// Initializes PDFium, `IsolatedVfs`, and pure-Rust engines inside `PdfWorkerService`.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_quirewise_mobile_worker_PdfWorkerNative_nativeInit<'local>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    native_lib_dir: JString<'local>,
) -> jni::sys::jstring {
    if WORKER.get().is_some() {
        return to_jstring(&mut env, &ok_json("true"));
    }
    let lib_dir: String = match env.get_string(&native_lib_dir) {
        Ok(s) => s.into(),
        Err(e) => return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string())),
    };
    if let Err(e) = IsolatedVfs::global() {
        return to_jstring(&mut env, &err_json(e.code, &e.message));
    }
    let tmp_dir = Path::new(VIRTUAL_ROOT).join("worker_tmp");
    match WorkerRuntime::init(
        Path::new(&lib_dir),
        Arc::new(AndroidFileStore),
        Arc::new(AndroidClock),
        Arc::new(AndroidLogger),
        SafetyLimits::default(),
        tmp_dir,
    ) {
        Ok(rt) => {
            let _ = WORKER.set(rt);
            to_jstring(&mut env, &ok_json("true"))
        }
        Err(e) => to_jstring(&mut env, &err_json(e.code, &e.message)),
    }
}

/// Executes a read-only `DocumentQuery` against an isolated virtual input file mapped from
/// `input_fd`, replacing `__FD_0__` in `query_json`.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_quirewise_mobile_worker_PdfWorkerNative_nativeRunQueryFd<'local>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    query_json: JString<'local>,
    input_fd: jint,
    input_name: JString<'local>,
) -> jni::sys::jstring {
    let Some(worker) = WORKER.get() else {
        return to_jstring(
            &mut env,
            &err_json(ErrorCode::Internal, "Worker is not initialized."),
        );
    };
    let vfs = match IsolatedVfs::global() {
        Ok(v) => v,
        Err(e) => return to_jstring(&mut env, &err_json(e.code, &e.message)),
    };
    let raw_query: String = match env.get_string(&query_json) {
        Ok(s) => s.into(),
        Err(e) => return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string())),
    };
    let raw_name: String = env
        .get_string(&input_name)
        .map(Into::into)
        .unwrap_or_else(|_| "document.pdf".to_owned());

    let (sid, in_dir, _, _) = vfs.new_session_dirs();
    let vpath = in_dir.join(sanitize_virtual_name(&raw_name, "document.pdf"));
    let limit = SafetyLimits::default().max_input_size.get();

    if let Err(msg) = mount_input_fd(vfs, &vpath, input_fd, limit) {
        vfs.clear_session(sid);
        return to_jstring(&mut env, &err_json(ErrorCode::PdfLimitExceeded, &msg));
    }

    let rewritten = raw_query.replace("__FD_0__", &vpath.to_string_lossy());
    let result = worker.query_json(&rewritten);
    vfs.clear_session(sid);

    match result {
        Ok(payload) => to_jstring(&mut env, &ok_json(&payload)),
        Err(e) => to_jstring(&mut env, &err_json(e.code, &e.message)),
    }
}

/// Executes a tool `UnitRequest` completely inside `IsolatedVfs`, requesting fresh output file
/// descriptors from `output_allocator.openOutputFd(fileName)` for every verified output artifact.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_quirewise_mobile_worker_PdfWorkerNative_nativeRunUnitFds<'local>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    unit_json: JString<'local>,
    input_fds: JIntArray<'local>,
    input_names: JObjectArray<'local>,
    output_allocator: JObject<'local>,
) -> jni::sys::jstring {
    let Some(worker) = WORKER.get() else {
        return to_jstring(
            &mut env,
            &err_json(ErrorCode::Internal, "Worker is not initialized."),
        );
    };
    let vfs = match IsolatedVfs::global() {
        Ok(v) => v,
        Err(e) => return to_jstring(&mut env, &err_json(e.code, &e.message)),
    };
    let raw_unit: String = match env.get_string(&unit_json) {
        Ok(s) => s.into(),
        Err(e) => return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string())),
    };
    let len = match env.get_array_length(&input_fds) {
        Ok(n) => n as usize,
        Err(e) => return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string())),
    };
    let mut fds = vec![0i32; len];
    if let Err(e) = env.get_int_array_region(&input_fds, 0, &mut fds) {
        return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string()));
    }

    let (sid, in_dir, _tmp_dir, out_dir) = vfs.new_session_dirs();
    let limit = SafetyLimits::default().max_input_size.get();
    let mut rewritten = raw_unit.replace("__WORK_DIR__", &out_dir.to_string_lossy());

    for (idx, raw_fd) in fds.iter().copied().enumerate() {
        let jname_res = env.get_object_array_element(&input_names, idx as i32);
        let fallback = format!("input_{idx}.pdf");
        let name = match jname_res {
            Ok(obj) if !obj.is_null() => {
                let js = JString::from(obj);
                env.get_string(&js)
                    .map(Into::into)
                    .unwrap_or_else(|_| fallback.clone())
            }
            _ => fallback.clone(),
        };
        let safe_name = sanitize_virtual_name(&name, &fallback);
        let vpath = in_dir.join(format!("i_{idx}")).join(safe_name);
        if let Err(msg) = mount_input_fd(vfs, &vpath, raw_fd, limit) {
            vfs.clear_session(sid);
            return to_jstring(&mut env, &err_json(ErrorCode::PdfLimitExceeded, &msg));
        }
        rewritten = rewritten.replace(&format!("__FD_{idx}__"), &vpath.to_string_lossy());
    }

    let ocr_guard = if let (Ok(vm), Ok(alloc_ref)) =
        (env.get_java_vm(), env.new_global_ref(&output_allocator))
    {
        Some(crate::ocr_android::install_ocr_host(Arc::new(
            move |png_bytes| {
                let mut jenv = vm
                    .attach_current_thread_as_daemon()
                    .map_err(|e| domain::DomainError::option("ocr", e.to_string()))?;
                let jarr = jenv
                    .byte_array_from_slice(png_bytes)
                    .map_err(|e| AppError::internal(&e.to_string()))?;
                let res = jenv
                    .call_method(
                        &alloc_ref,
                        "recognizePng",
                        "([B)Ljava/lang/String;",
                        &[JValue::Object(&jarr)],
                    )
                    .map_err(|e| AppError::internal(&e.to_string()))?;
                let jstr_obj = res.l().map_err(|e| AppError::internal(&e.to_string()))?;
                let jstr = JString::from(jstr_obj);
                let out: String = jenv
                    .get_string(&jstr)
                    .map_err(|e| AppError::internal(&e.to_string()))?
                    .into();
                Ok(out)
            },
        )))
    } else {
        None
    };

    let run_result: Result<application::run_tool::UnitRequest, _> =
        serde_json::from_str(&rewritten);
    let artifacts = match run_result {
        Ok(req) => worker.run_unit(
            &req,
            &application::CancellationToken::new(),
            &application::NoProgress,
        ),
        Err(e) => {
            drop(ocr_guard);
            vfs.clear_session(sid);
            return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string()));
        }
    };
    drop(ocr_guard);

    let artifacts = match artifacts {
        Ok(list) => list,
        Err(e) => {
            vfs.clear_session(sid);
            return to_jstring(&mut env, &err_json(e.code, &e.message));
        }
    };

    let mut out_entries = Vec::with_capacity(artifacts.len());
    for artifact in artifacts {
        let name = artifact
            .path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("output.pdf")
            .to_owned();
        let bytes = match vfs.take_bytes(&artifact.path) {
            Ok(b) => b,
            Err(e) => {
                vfs.clear_session(sid);
                return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string()));
            }
        };
        let jname = match env.new_string(&name) {
            Ok(s) => s,
            Err(e) => {
                vfs.clear_session(sid);
                return to_jstring(&mut env, &err_json(ErrorCode::Internal, &e.to_string()));
            }
        };
        let fd_val = env.call_method(
            &output_allocator,
            "openOutputFd",
            "(Ljava/lang/String;)I",
            &[JValue::Object(&jname)],
        );
        let out_fd = match fd_val.and_then(|v| v.i()) {
            Ok(fd) if fd >= 0 => fd,
            _ => {
                vfs.clear_session(sid);
                return to_jstring(
                    &mut env,
                    &err_json(
                        ErrorCode::Internal,
                        "Failed allocating host output descriptor.",
                    ),
                );
            }
        };
        let owned_out = match dup_raw_fd(out_fd) {
            Ok(o) => o,
            Err(msg) => {
                vfs.clear_session(sid);
                return to_jstring(&mut env, &err_json(ErrorCode::Internal, &msg));
            }
        };
        let mut out_file = File::from(owned_out);
        if let Err(e) = out_file.write_all(&bytes).and_then(|()| out_file.flush()) {
            vfs.clear_session(sid);
            return to_jstring(
                &mut env,
                &err_json(
                    ErrorCode::Internal,
                    &format!("Writing verified output failed: {e}"),
                ),
            );
        }
        let _ = out_file.sync_all();
        out_entries.push(json!({
            "file_name": name,
            "pages": artifact.pages,
            "bytes": artifact.bytes,
        }));
    }

    vfs.clear_session(sid);
    let json_payload = serde_json::to_string(&out_entries).unwrap_or_else(|_| "[]".to_owned());
    to_jstring(&mut env, &ok_json(&json_payload))
}
