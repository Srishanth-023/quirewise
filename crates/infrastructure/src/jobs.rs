//! Job manager: runs batches in the background, streams events, supports cancel and retry.
//!
//! It wraps [`JobQueue`] so the Tauri shell only forwards commands and events.

use application::batch::{BatchReport, FileReport};
use application::dto::{BatchEvent, DownloadedOutput};
use application::{AppError, CancellationToken, ProgressEvent, UnitRunner};
use domain::ErrorCode;
use domain::job::JobStatus;
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, PoisonError};

use crate::file_store::copy_unique_to_dir;
use crate::paths::default_downloads_dir;
use crate::queue::{BatchObserver, BatchRequest, DeliveryMode, JobQueue};

/// Receives events from running jobs. Called from worker threads.
pub trait EventSink: Send + Sync {
    /// Delivers one event to the UI.
    fn emit(&self, event: BatchEvent);
}

struct JobEntry {
    request: BatchRequest,
    cancel: CancellationToken,
    report: Option<BatchReport>,
    running: bool,
    outputs: HashSet<PathBuf>,
    downloaded: HashMap<PathBuf, PathBuf>,
}

type Jobs = Arc<Mutex<HashMap<u64, JobEntry>>>;

const MAX_RETAINED_JOBS: usize = 128;
/// Maximum concurrent active batch jobs admitted before backpressure rejects new submissions.
pub const MAX_ACTIVE_JOBS: usize = 8;

/// Summary of orphaned staged job directories reconciled on startup.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RecoveryReport {
    /// Number of orphaned `job-*` folders inspected.
    pub inspected_dirs: usize,
    /// Number of valid completed PDF artifacts moved to `recovered/`.
    pub recovered_pdfs: usize,
    /// Number of incomplete/non-PDF temporary files removed.
    pub cleaned_partials: usize,
}

/// Reconciles orphaned `job-*` staging folders left behind by an interrupted process:
/// valid `%PDF-` outputs are preserved in `<stage_root>/recovered/`, while incomplete or
/// zero-byte artifacts and empty job directories are cleaned up.
pub fn reconcile_staged_jobs(stage_root: &Path) -> RecoveryReport {
    let mut report = RecoveryReport::default();
    let Ok(entries) = std::fs::read_dir(stage_root) else {
        return report;
    };
    let recovered_dir = stage_root.join("recovered");
    for entry in entries.flatten() {
        let path = entry.path();
        let name = entry.file_name();
        let Some(name_str) = name.to_str() else {
            continue;
        };
        if !path.is_dir() || !name_str.starts_with("job-") {
            continue;
        }
        report.inspected_dirs += 1;
        if let Ok(files) = std::fs::read_dir(&path) {
            for file in files.flatten() {
                let fpath = file.path();
                if !fpath.is_file() {
                    continue;
                }
                let is_valid_pdf = std::fs::File::open(&fpath)
                    .ok()
                    .and_then(|mut f| {
                        use std::io::Read;
                        let mut hdr = [0u8; 5];
                        f.read_exact(&mut hdr).ok().map(|_| &hdr == b"%PDF-")
                    })
                    .unwrap_or(false);
                if is_valid_pdf
                    && fpath
                        .extension()
                        .and_then(|e| e.to_str())
                        .is_some_and(|e| e.eq_ignore_ascii_case("pdf"))
                    && std::fs::create_dir_all(&recovered_dir).is_ok()
                    && let Some(fname) = fpath.file_name()
                {
                    let dest =
                        recovered_dir.join(format!("{name_str}-{}", fname.to_string_lossy()));
                    if !dest.exists() && std::fs::rename(&fpath, &dest).is_ok() {
                        report.recovered_pdfs += 1;
                        continue;
                    }
                }
                if std::fs::remove_file(&fpath).is_ok() {
                    report.cleaned_partials += 1;
                }
            }
        }
        let _ = std::fs::remove_dir(&path);
    }
    report
}

fn lock(jobs: &Jobs) -> std::sync::MutexGuard<'_, HashMap<u64, JobEntry>> {
    jobs.lock().unwrap_or_else(PoisonError::into_inner)
}

fn evict_finished_jobs(jobs: &mut HashMap<u64, JobEntry>, max_retained: usize) {
    if jobs.len() <= max_retained {
        return;
    }
    let mut finished_ids: Vec<u64> = jobs
        .iter()
        .filter_map(|(&id, entry)| (!entry.running).then_some(id))
        .collect();
    finished_ids.sort_unstable();
    let mut excess = jobs.len().saturating_sub(max_retained);
    for id in finished_ids {
        if excess == 0 {
            break;
        }
        jobs.remove(&id);
        excess -= 1;
    }
}

struct Observer {
    job: u64,
    saved: bool,
    sink: Arc<dyn EventSink>,
}

impl BatchObserver for Observer {
    fn on_progress(&self, unit: usize, event: ProgressEvent) {
        self.sink.emit(BatchEvent::Progress {
            job: self.job,
            unit,
            done: event.done,
            total: event.total,
        });
    }

    fn on_finished(&self, unit: usize, report: &FileReport) {
        self.sink.emit(BatchEvent::UnitFinished {
            job: self.job,
            unit,
            status: report.status,
            error: report.error.clone(),
            outputs: report.outputs.clone(),
            saved: self.saved,
        });
    }
}

/// Runs and tracks batch jobs.
pub struct JobManager {
    runner: Arc<dyn UnitRunner>,
    slots: usize,
    sink: Arc<dyn EventSink>,
    stage_root: PathBuf,
    downloads_dir: PathBuf,
    download_lock: Arc<Mutex<()>>,
    jobs: Jobs,
    next_id: AtomicU64,
}

impl JobManager {
    /// Creates a manager that runs units with `slots` at a time, using environment defaults for
    /// staging and Downloads folders.
    pub fn new(runner: Arc<dyn UnitRunner>, slots: usize, sink: Arc<dyn EventSink>) -> Self {
        let stage_root = std::env::temp_dir().join("Quirewise-jobs");
        let downloads_dir = default_downloads_dir().unwrap_or_else(|_| std::env::temp_dir());
        Self::with_dirs(runner, slots, sink, stage_root, downloads_dir)
    }

    /// Creates a manager with explicit staging and Downloads folders, reconciling any orphaned
    /// staged outputs left behind by an interrupted session.
    pub fn with_dirs(
        runner: Arc<dyn UnitRunner>,
        slots: usize,
        sink: Arc<dyn EventSink>,
        stage_root: PathBuf,
        downloads_dir: PathBuf,
    ) -> Self {
        let _ = reconcile_staged_jobs(&stage_root);
        Self {
            runner,
            slots,
            sink,
            stage_root,
            downloads_dir,
            download_lock: Arc::new(Mutex::new(())),
            jobs: Arc::new(Mutex::new(HashMap::new())),
            next_id: AtomicU64::new(1),
        }
    }

    /// Number of currently running batch jobs.
    pub fn active_count(&self) -> usize {
        lock(&self.jobs).values().filter(|e| e.running).count()
    }

    /// Starts a batch in the background with active-job backpressure (`MAX_ACTIVE_JOBS`).
    pub fn try_start(&self, mut request: BatchRequest) -> Result<u64, AppError> {
        {
            let guard = lock(&self.jobs);
            let active = guard.values().filter(|e| e.running).count();
            if active >= MAX_ACTIVE_JOBS {
                return Err(AppError::new(
                    ErrorCode::JobCancelled,
                    format!(
                        "Too many active jobs ({active}/{MAX_ACTIVE_JOBS}). Wait for a running job to finish or cancel one before starting another."
                    ),
                ));
            }
        }
        let job = self.next_id.fetch_add(1, Ordering::SeqCst);
        if request.delivery != DeliveryMode::Direct && request.output_dir.is_none() {
            request.output_dir = Some(self.stage_root.join(format!("job-{job}")));
        }
        let cancel = CancellationToken::new();
        {
            let mut guard = lock(&self.jobs);
            guard.insert(
                job,
                JobEntry {
                    request: request.clone(),
                    cancel: cancel.clone(),
                    report: None,
                    running: true,
                    outputs: HashSet::new(),
                    downloaded: HashMap::new(),
                },
            );
            evict_finished_jobs(&mut guard, MAX_RETAINED_JOBS);
        }
        self.spawn(job, request, cancel, None);
        Ok(job)
    }

    /// Starts a batch in the background and returns its job id.
    pub fn start(&self, mut request: BatchRequest) -> u64 {
        let job = self.next_id.fetch_add(1, Ordering::SeqCst);
        if request.delivery != DeliveryMode::Direct && request.output_dir.is_none() {
            request.output_dir = Some(self.stage_root.join(format!("job-{job}")));
        }
        let cancel = CancellationToken::new();
        {
            let mut guard = lock(&self.jobs);
            guard.insert(
                job,
                JobEntry {
                    request: request.clone(),
                    cancel: cancel.clone(),
                    report: None,
                    running: true,
                    outputs: HashSet::new(),
                    downloaded: HashMap::new(),
                },
            );
            evict_finished_jobs(&mut guard, MAX_RETAINED_JOBS);
        }
        self.spawn(job, request, cancel, None);
        job
    }

    /// Runs again only the units that failed. Fails when the job is unknown, still running, or
    /// has nothing to retry. The job keeps its id; results arrive as events again.
    pub fn retry_failed(&self, job: u64) -> Result<(), AppError> {
        let (request, previous, cancel) = {
            let mut jobs = lock(&self.jobs);
            let entry = jobs
                .get_mut(&job)
                .ok_or_else(|| AppError::internal("finding that job"))?;
            let nothing =
                || domain::DomainError::option("retry", "there are no failed files to retry");
            let previous = match (&entry.report, entry.running) {
                (Some(report), false) if !report.retryable().is_empty() => report.clone(),
                _ => return Err(nothing().into()),
            };
            entry.running = true;
            entry.cancel = CancellationToken::new();
            (entry.request.clone(), previous, entry.cancel.clone())
        };
        self.spawn(job, request, cancel, Some(previous));
        Ok(())
    }

    /// Asks a running job to stop. Returns false when the job is unknown.
    pub fn cancel(&self, job: u64) -> bool {
        match lock(&self.jobs).get(&job) {
            Some(entry) => {
                entry.cancel.cancel();
                true
            }
            None => false,
        }
    }

    /// True when `path` was produced by some job. Used to restrict "open" and "show in folder".
    pub fn is_known_output(&self, path: &Path) -> bool {
        lock(&self.jobs).values().any(|e| e.outputs.contains(path))
    }

    /// Saves finished outputs produced by Quirewise into the Downloads folder, picking free
    /// non-colliding file names and never overwriting existing files.
    pub fn download_outputs(&self, paths: &[PathBuf]) -> Result<Vec<DownloadedOutput>, AppError> {
        {
            let guard = lock(&self.jobs);
            for path in paths {
                if !guard.values().any(|e| e.outputs.contains(path)) {
                    return Err(AppError::new(
                        ErrorCode::PathDenied,
                        "Only files that Quirewise just created can be downloaded from here.",
                    ));
                }
            }
        }
        let mut results = Vec::with_capacity(paths.len());
        let _dl_guard = self
            .download_lock
            .lock()
            .unwrap_or_else(PoisonError::into_inner);
        for source in paths {
            let existing = {
                let guard = lock(&self.jobs);
                guard
                    .values()
                    .find_map(|e| e.downloaded.get(source))
                    .filter(|dest| dest.is_file())
                    .cloned()
            };
            if let Some(dest) = existing {
                results.push(DownloadedOutput {
                    source: source.clone(),
                    path: dest,
                });
                continue;
            }
            if !source.is_file() {
                return Err(AppError::new(
                    ErrorCode::PathDenied,
                    "The ready result file is no longer available. Run the tool again.",
                ));
            }
            let dest = copy_unique_to_dir(&self.downloads_dir, source)?;
            let mut guard = lock(&self.jobs);
            for entry in guard.values_mut() {
                if entry.outputs.contains(source) {
                    entry.outputs.insert(dest.clone());
                    entry.downloaded.insert(source.clone(), dest.clone());
                }
            }
            results.push(DownloadedOutput {
                source: source.clone(),
                path: dest,
            });
        }
        Ok(results)
    }

    /// Overall status of a job, if it exists.
    pub fn status(&self, job: u64) -> Option<JobStatus> {
        let jobs = lock(&self.jobs);
        let entry = jobs.get(&job)?;
        Some(if entry.running {
            JobStatus::Running
        } else {
            entry
                .report
                .as_ref()
                .map_or(JobStatus::Queued, BatchReport::status)
        })
    }

    fn spawn(
        &self,
        job: u64,
        request: BatchRequest,
        cancel: CancellationToken,
        previous: Option<BatchReport>,
    ) {
        let queue = JobQueue::with_downloads(
            Arc::clone(&self.runner),
            self.slots,
            self.downloads_dir.clone(),
            Arc::clone(&self.download_lock),
        );
        let sink = Arc::clone(&self.sink);
        let jobs = Arc::clone(&self.jobs);
        let saved = request.delivery != DeliveryMode::StageOnly;
        let auto = request.delivery == DeliveryMode::AutoDownload;
        std::thread::spawn(move || {
            let observer = Observer {
                job,
                saved,
                sink: Arc::clone(&sink),
            };
            let report = match previous {
                Some(previous) => queue.retry_failed(&request, &previous, &cancel, &observer),
                None => queue.run(&request, &cancel, &observer),
            };
            let status = report.status();
            {
                let mut guard = lock(&jobs);
                if let Some(entry) = guard.get_mut(&job) {
                    for artifact in report.files.iter().flat_map(|f| f.outputs.iter()) {
                        entry.outputs.insert(artifact.path.clone());
                        if auto {
                            entry
                                .downloaded
                                .insert(artifact.path.clone(), artifact.path.clone());
                        }
                    }
                    entry.report = Some(report);
                    entry.running = false;
                }
            }
            sink.emit(BatchEvent::JobFinished { job, status });
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use application::{InputDoc, InputMode, OutputArtifact, ProgressSink, UnitRequest};
    use domain::job::FileStatus;
    use domain::naming::OutputNamingPattern;
    use domain::{ErrorCode, ToolId, ToolOptions};
    use std::sync::mpsc::{Receiver, Sender, channel};
    use std::time::Duration;

    struct Collect(Mutex<Sender<BatchEvent>>);
    impl EventSink for Collect {
        fn emit(&self, event: BatchEvent) {
            let _ = self.0.lock().unwrap().send(event);
        }
    }

    /// Fails files named `bad*` the first time only, so a retry can succeed.
    struct Runner {
        attempts: Mutex<HashMap<String, u32>>,
    }
    impl UnitRunner for Runner {
        fn run_unit(
            &self,
            request: &UnitRequest,
            cancel: &CancellationToken,
            progress: &dyn ProgressSink,
        ) -> Result<Vec<OutputArtifact>, AppError> {
            cancel.check()?;
            progress.report(ProgressEvent { done: 1, total: 1 });
            let name = request.inputs[0].path.to_string_lossy().into_owned();
            let n = {
                let mut a = self.attempts.lock().unwrap();
                let n = a.entry(name.clone()).or_insert(0);
                *n += 1;
                *n
            };
            if name.contains("bad") && n == 1 {
                return Err(AppError::new(ErrorCode::PdfDamaged, "damaged"));
            }
            Ok(vec![OutputArtifact {
                path: PathBuf::from(format!("{name}.out")),
                pages: Some(1),
                bytes: 1,
            }])
        }
    }

    fn manager() -> (JobManager, Receiver<BatchEvent>) {
        let (tx, rx) = channel();
        let runner = Arc::new(Runner {
            attempts: Mutex::new(HashMap::new()),
        });
        (
            JobManager::new(runner, 2, Arc::new(Collect(Mutex::new(tx)))),
            rx,
        )
    }

    fn request(names: &[&str]) -> BatchRequest {
        BatchRequest {
            without_files: false,
            tool: ToolId::Rotate,
            mode: InputMode::PerFile,
            options: ToolOptions::defaults_for(ToolId::Rotate),
            inputs: names.iter().map(|n| InputDoc::new(*n)).collect(),
            output_dir: None,
            naming_pattern: OutputNamingPattern::default(),
            recipe: None,
            delivery: DeliveryMode::Direct,
        }
    }

    fn until_finished(rx: &Receiver<BatchEvent>) -> (Vec<BatchEvent>, JobStatus) {
        let mut seen = Vec::new();
        loop {
            let event = rx
                .recv_timeout(Duration::from_secs(10))
                .expect("job events arrive");
            if let BatchEvent::JobFinished { status, .. } = event {
                return (seen, status);
            }
            seen.push(event);
        }
    }

    #[test]
    fn streams_progress_and_results_then_finishes() {
        let (m, rx) = manager();
        let job = m.start(request(&["a.pdf", "b.pdf"]));
        let (events, status) = until_finished(&rx);
        assert_eq!(status, JobStatus::Completed);
        assert_eq!(
            events
                .iter()
                .filter(|e| matches!(e, BatchEvent::Progress { .. }))
                .count(),
            2
        );
        assert_eq!(
            events
                .iter()
                .filter(|e| matches!(
                    e,
                    BatchEvent::UnitFinished {
                        status: FileStatus::Done,
                        ..
                    }
                ))
                .count(),
            2
        );
        assert_eq!(m.status(job), Some(JobStatus::Completed));
        assert!(m.is_known_output(Path::new("a.pdf.out")));
        assert!(!m.is_known_output(Path::new("C:\\Windows\\System32\\cmd.exe")));
    }

    #[test]
    fn retry_runs_only_the_failed_files() {
        let (m, rx) = manager();
        let job = m.start(request(&["ok.pdf", "bad.pdf"]));
        let (_, first) = until_finished(&rx);
        assert_eq!(first, JobStatus::CompletedWithErrors);

        m.retry_failed(job).unwrap();
        let (events, second) = until_finished(&rx);
        assert_eq!(second, JobStatus::Completed);
        let finished: Vec<usize> = events
            .iter()
            .filter_map(|e| match e {
                BatchEvent::UnitFinished { unit, .. } => Some(*unit),
                _ => None,
            })
            .collect();
        assert_eq!(finished, vec![1], "only the failed unit ran again");
        assert!(m.retry_failed(job).is_err(), "nothing left to retry");
    }

    #[test]
    fn cancel_and_unknown_jobs() {
        let (m, _rx) = manager();
        assert!(!m.cancel(999));
        assert!(m.retry_failed(999).is_err());
        assert_eq!(m.status(999), None);
    }

    struct StagingRunner;
    impl UnitRunner for StagingRunner {
        fn run_unit(
            &self,
            request: &UnitRequest,
            _: &CancellationToken,
            _: &dyn ProgressSink,
        ) -> Result<Vec<OutputArtifact>, AppError> {
            let dir = request.output_dir.as_ref().unwrap();
            std::fs::create_dir_all(dir).unwrap();
            let stem = request.inputs[0].stem();
            let path = dir.join(format!("{stem} (merged).pdf"));
            std::fs::write(&path, format!("%PDF-1.7 {stem}").as_bytes()).unwrap();
            Ok(vec![OutputArtifact {
                path,
                pages: Some(1),
                bytes: 10,
            }])
        }
    }

    #[test]
    fn staged_job_waits_for_download_and_then_writes_to_downloads() {
        let stage = tempfile::tempdir().unwrap();
        let downloads = tempfile::tempdir().unwrap();
        let (tx, rx) = channel();
        let m = JobManager::with_dirs(
            Arc::new(StagingRunner),
            2,
            Arc::new(Collect(Mutex::new(tx))),
            stage.path().to_path_buf(),
            downloads.path().to_path_buf(),
        );
        let mut req = request(&["C:\\a\\doc.pdf", "D:\\b\\doc.pdf"]);
        req.delivery = DeliveryMode::StageOnly;
        let _job = m.start(req);
        let (events, status) = until_finished(&rx);
        assert_eq!(status, JobStatus::Completed);
        assert_eq!(
            std::fs::read_dir(downloads.path()).unwrap().count(),
            0,
            "Downloads stays empty before user clicks Download"
        );
        let mut staged = Vec::new();
        for event in events {
            if let BatchEvent::UnitFinished { outputs, saved, .. } = event {
                assert!(!saved);
                staged.extend(outputs.into_iter().map(|o| o.path));
            }
        }
        assert_eq!(staged.len(), 2);
        let downloaded = m.download_outputs(&staged).unwrap();
        assert_eq!(downloaded.len(), 2);
        assert!(
            downloaded
                .iter()
                .all(|d| d.path.parent() == Some(downloads.path()))
        );
        assert_ne!(downloaded[0].path, downloaded[1].path, "collision handled");
        assert!(m.is_known_output(&downloaded[0].path));
        // Repeating the download for an existing file is idempotent.
        let again = m.download_outputs(&[staged[0].clone()]).unwrap();
        assert_eq!(again[0].path, downloaded[0].path);
        // Rejects unknown paths.
        assert_eq!(
            m.download_outputs(&[PathBuf::from("C:\\Windows\\System32\\cmd.exe")])
                .unwrap_err()
                .code,
            ErrorCode::PathDenied
        );
    }

    #[test]
    fn auto_download_saves_to_downloads_and_cleans_staging() {
        let stage = tempfile::tempdir().unwrap();
        let downloads = tempfile::tempdir().unwrap();
        let (tx, rx) = channel();
        let m = JobManager::with_dirs(
            Arc::new(StagingRunner),
            2,
            Arc::new(Collect(Mutex::new(tx))),
            stage.path().to_path_buf(),
            downloads.path().to_path_buf(),
        );
        let mut req = request(&["C:\\a\\doc.pdf", "D:\\b\\doc.pdf"]);
        req.delivery = DeliveryMode::AutoDownload;
        let _job = m.start(req);
        let (events, status) = until_finished(&rx);
        assert_eq!(status, JobStatus::Completed);
        let mut out_paths = Vec::new();
        for event in events {
            if let BatchEvent::UnitFinished { outputs, saved, .. } = event {
                assert!(saved);
                out_paths.extend(outputs.into_iter().map(|o| o.path));
            }
        }
        assert_eq!(out_paths.len(), 2);
        assert!(
            out_paths
                .iter()
                .all(|p| p.parent() == Some(downloads.path()) && p.is_file())
        );
        assert_ne!(out_paths[0], out_paths[1]);
    }

    #[test]
    fn evict_finished_jobs_keeps_running_and_newest_finished() {
        let mut map = HashMap::new();
        for id in 1..=5_u64 {
            map.insert(
                id,
                JobEntry {
                    request: request(&["a.pdf"]),
                    cancel: CancellationToken::new(),
                    report: None,
                    running: id == 1, // job 1 is still running; 2..=5 are finished
                    outputs: HashSet::new(),
                    downloaded: HashMap::new(),
                },
            );
        }
        evict_finished_jobs(&mut map, 3);
        assert_eq!(map.len(), 3);
        assert!(map.contains_key(&1), "running job must never be evicted");
        assert!(!map.contains_key(&2), "oldest finished job evicted");
        assert!(!map.contains_key(&3), "second oldest finished job evicted");
        assert!(map.contains_key(&4));
        assert!(map.contains_key(&5));
    }

    #[test]
    fn reconcile_staged_jobs_recovers_valid_pdfs_and_cleans_partials() {
        let dir = tempfile::tempdir().unwrap();
        let j1 = dir.path().join("job-10");
        let j2 = dir.path().join("job-11");
        std::fs::create_dir_all(&j1).unwrap();
        std::fs::create_dir_all(&j2).unwrap();
        std::fs::write(j1.join("good.pdf"), b"%PDF-1.7\n%%EOF\n").unwrap();
        std::fs::write(j1.join("partial.tmp"), b"incomplete").unwrap();
        std::fs::write(j2.join("empty.pdf"), b"").unwrap();

        let report = reconcile_staged_jobs(dir.path());
        assert_eq!(report.inspected_dirs, 2);
        assert_eq!(report.recovered_pdfs, 1);
        assert_eq!(report.cleaned_partials, 2);
        assert!(dir.path().join("recovered/job-10-good.pdf").is_file());
        assert!(!j1.exists());
        assert!(!j2.exists());
    }

    #[test]
    fn try_start_enforces_active_job_backpressure() {
        let (m, _rx) = manager();
        {
            let mut guard = lock(&m.jobs);
            for id in 1..=(MAX_ACTIVE_JOBS as u64) {
                guard.insert(
                    id,
                    JobEntry {
                        request: request(&["a.pdf"]),
                        cancel: CancellationToken::new(),
                        report: None,
                        running: true,
                        outputs: HashSet::new(),
                        downloaded: HashMap::new(),
                    },
                );
            }
        }
        assert_eq!(m.active_count(), MAX_ACTIVE_JOBS);
        assert!(m.try_start(request(&["b.pdf"])).is_err());
    }
}
