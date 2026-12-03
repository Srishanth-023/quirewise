//! `quirewise-worker.exe`: parses untrusted PDFs inside a Job Object and serves the app over stdio.
#![forbid(unsafe_code)]

use domain::limits::SafetyLimits;
use domain::units::Bytes;
use infrastructure::{AppPaths, AtomicFileStore, NativePaths, SystemClock, TracingLogger};
use quirewise_worker::engine::{Engines, build_services};
use quirewise_worker::job_object::{JobLimits, confine_current_process, is_confined};
use std::process::ExitCode;
use std::sync::Arc;

/// Reads `--name value` from an iterator of args, falling back to `default` when absent or malformed.
fn arg_number_from<I>(args: I, name: &str, default: u64) -> u64
where
    I: IntoIterator<Item = String>,
{
    let mut iter = args.into_iter();
    while let Some(arg) = iter.next() {
        if arg == name {
            return iter.next().and_then(|v| v.parse().ok()).unwrap_or(default);
        }
    }
    default
}

fn parse_safety_limits_from(args: &[String], defaults: SafetyLimits) -> SafetyLimits {
    let clamp_u32 = |name: &str, fallback: u32| -> u32 {
        let raw = arg_number_from(args.iter().cloned(), name, u64::from(fallback));
        u32::try_from(raw).unwrap_or(fallback).max(1)
    };
    SafetyLimits {
        max_memory: Bytes::new(
            arg_number_from(
                args.iter().cloned(),
                "--max-memory-bytes",
                defaults.max_memory.get(),
            )
            .max(1),
        ),
        max_cpu_seconds: clamp_u32("--max-cpu-seconds", defaults.max_cpu_seconds),
        job_timeout_seconds: defaults.job_timeout_seconds,
        max_input_size: Bytes::new(
            arg_number_from(
                args.iter().cloned(),
                "--max-input-bytes",
                defaults.max_input_size.get(),
            )
            .max(1),
        ),
        max_pages: clamp_u32("--max-pages", defaults.max_pages),
        max_objects: clamp_u32("--max-objects", defaults.max_objects),
        max_decompression_ratio: clamp_u32(
            "--max-decompression-ratio",
            defaults.max_decompression_ratio,
        ),
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    let effective_limits = parse_safety_limits_from(&args, SafetyLimits::default());
    let limits = JobLimits {
        memory_bytes: effective_limits.max_memory.get(),
        cpu_seconds: u64::from(effective_limits.max_cpu_seconds),
    };
    // Refuse to parse untrusted input unconfined.
    let _job = match confine_current_process(limits) {
        Ok(guard) => guard,
        Err(_) => {
            eprintln!("quirewise-worker: could not apply safety limits");
            return ExitCode::from(2);
        }
    };

    // Self-test used by the test suite: report whether confinement is really in effect.
    if std::env::args().any(|a| a == "--check-confinement") {
        println!("confined={}", is_confined());
        return ExitCode::SUCCESS;
    }

    let engines = match NativePaths::from_environment().and_then(|paths| Engines::load(&paths)) {
        Ok(engines) => engines,
        Err(error) => {
            eprintln!("quirewise-worker: {error}");
            return ExitCode::from(3);
        }
    };

    let temp_root = AppPaths::from_environment()
        .map(|paths| paths.temp_root)
        .unwrap_or_else(|_| std::env::temp_dir().join("Quirewise"));
    let services = match build_services(
        &engines,
        Arc::new(AtomicFileStore),
        Arc::new(SystemClock),
        Arc::new(TracingLogger),
        effective_limits,
        temp_root,
    ) {
        Ok(services) => services,
        Err(error) => {
            eprintln!("quirewise-worker: {error}");
            return ExitCode::from(1);
        }
    };

    match quirewise_worker::serve(std::io::stdin().lock(), std::io::stdout(), services) {
        Ok(()) => ExitCode::SUCCESS,
        Err(_) => ExitCode::from(1),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_safety_limits_applies_cli_overrides() {
        let args: Vec<String> = [
            "quirewise-worker",
            "--max-memory-bytes",
            "1048576",
            "--max-cpu-seconds",
            "45",
            "--max-input-bytes",
            "2097152",
            "--max-pages",
            "250",
            "--max-objects",
            "10000",
            "--max-decompression-ratio",
            "50",
        ]
        .into_iter()
        .map(str::to_owned)
        .collect();
        let limits = parse_safety_limits_from(&args, SafetyLimits::default());
        assert_eq!(limits.max_memory.get(), 1_048_576);
        assert_eq!(limits.max_cpu_seconds, 45);
        assert_eq!(limits.max_input_size.get(), 2_097_152);
        assert_eq!(limits.max_pages, 250);
        assert_eq!(limits.max_objects, 10_000);
        assert_eq!(limits.max_decompression_ratio, 50);
    }
}
