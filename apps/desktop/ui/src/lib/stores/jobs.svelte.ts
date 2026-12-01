import type { UnlistenFn } from '@tauri-apps/api/event';
import { ipc, onBatchEvent, toAppError, type BatchEvent } from '../ipc/client';
import type { JobStatus, ToolDescriptor } from '../ipc/generated';
import {
  applyDownloads,
  pendingDownloadPaths,
  performDownload,
  toTrackedOutputs,
  uniqueOutputs,
  type TrackedOutput,
} from '../features/queue/results';
import { files } from './files.svelte';
import { organizer } from '../features/organize/organizer.svelte';
import { toolOptions } from './options.svelte';
import { runsWithoutFiles } from '../forms/toolForms';
import { settings } from './settings.svelte';
import { toasts } from './toasts.svelte';

/**
 * Batch job state. A job's units map to files: one unit per file for per-file tools, or a single
 * unit covering every file for merge-style tools.
 */
class Jobs {
  current = $state<number | null>(null);
  running = $state(false);
  cancelling = $state(false);
  downloading = $state(false);
  startFailed = $state(false);
  status = $state<JobStatus | null>(null);
  /** Result files of the last finished job, for the completion panel. */
  results = $state<TrackedOutput[]>([]);
  #unitFiles: number[][] = [];
  /** Results of runs that had no file to attach them to, such as a printed web address. */
  #extra: TrackedOutput[] = [];
  #listener: Promise<UnlistenFn> | undefined;
  #earlyEvents: BatchEvent[] | null = null;

  /** Starts listening for batch events. Safe to call more than once. */
  async listen(): Promise<void> {
    this.#listener ??= onBatchEvent((event) => {
      if (this.#earlyEvents) this.#earlyEvents.push(event);
      else this.#apply(event);
    }).catch((error: unknown) => {
      this.#listener = undefined;
      throw error;
    });
    await this.#listener;
  }

  stop(): void {
    void this.#listener?.then((unlisten) => unlisten(), () => undefined);
    this.#listener = undefined;
  }

  /** Runs `tool` on every file in the work list. */
  async run(tool: ToolDescriptor): Promise<void> {
    const noFiles = files.entries.length === 0 && runsWithoutFiles(tool.id, toolOptions.values(tool));
    if (this.running || files.adding || (files.entries.length === 0 && !noFiles)) return;
    const entries = files.entries;
    this.#extra = [];
    this.#unitFiles = noFiles
      ? [[]]
      : tool.input_mode === 'per-file'
        ? entries.map((e) => [e.id])
        : [entries.map((e) => e.id)];
    // The organizer names files by their place in the list, which may have changed since the last edit.
    if (tool.id === 'organize') organizer.publish();
    files.resetStatuses();
    this.results = [];
    this.current = null;
    this.downloading = false;
    this.startFailed = false;
    this.status = 'running';
    this.running = true;
    try {
      await this.listen();
      // A fast worker can finish before Tauri delivers the job id from runBatch.
      const early: BatchEvent[] = [];
      this.#earlyEvents = early;
      this.current = await ipc.runBatch({
        tool: tool.id,
        options: toolOptions.request(
          tool,
          entries.map((e) => e.id),
        ),
        inputs: entries.map((e) => ({ path: e.path, password: files.passwordFor(e.id) })),
        output_dir: null,
        naming_pattern: null,
        auto_download: settings.value?.auto_download ?? false,
      });
      for (const event of early) this.#apply(event);
    } catch (error) {
      this.running = false;
      this.status = null;
      this.startFailed = true;
      toasts.error(toAppError(error));
    } finally {
      this.#earlyEvents = null;
    }
  }

  async cancel(): Promise<void> {
    if (this.current === null || !this.running || this.cancelling) return;
    this.cancelling = true;
    try {
      if (!(await ipc.cancelJob(this.current))) this.cancelling = false;
    } catch (error) {
      this.cancelling = false;
      toasts.error(toAppError(error));
    }
  }

  async retryFailed(): Promise<void> {
    if (this.current === null || this.running || files.adding) return;
    const previous = this.status;
    this.running = true;
    this.status = 'running';
    try {
      await ipc.retryFailed(this.current);
    } catch (error) {
      this.running = false;
      this.status = previous;
      toasts.error(toAppError(error));
    }
  }

  get hasFailures(): boolean {
    return files.entries.some((e) =>
      ['wrong-password', 'damaged', 'out-of-range', 'failed'].includes(e.status),
    );
  }

  /** Saves staged outputs from this job into the user's Downloads folder. */
  async download(paths?: string[]): Promise<void> {
    const targets = paths ?? pendingDownloadPaths(this.results);
    if (targets.length === 0 || this.downloading) return;
    this.downloading = true;
    try {
      const downloaded = await performDownload(targets);
      if (!downloaded) return;
      this.#extra = applyDownloads(this.#extra, downloaded);
      for (const entry of files.entries) {
        const updated = applyDownloads(entry.outputs, downloaded);
        if (updated !== entry.outputs) files.patch(entry.id, { outputs: updated });
      }
      this.results = applyDownloads(this.results, downloaded);
    } finally {
      this.downloading = false;
    }
  }

  #apply(event: BatchEvent): void {
    if (event.job !== this.current) return;
    const ids = this.#unitFiles[event.type === 'job-finished' ? 0 : event.unit] ?? [];
    switch (event.type) {
      case 'progress':
        for (const id of ids) {
          files.patch(id, { status: 'running', progress: { done: event.done, total: event.total } });
        }
        break;
      case 'unit-finished': {
        const outputs = toTrackedOutputs(event.outputs, event.saved ?? false);
        if (ids.length === 0) {
          this.#extra = [...this.#extra, ...outputs];
          if (event.error) toasts.error(event.error);
        }
        for (const id of ids) {
          files.patch(id, {
            status: event.status,
            error: event.error ?? undefined,
            outputs,
            progress: undefined,
          });
        }
        break;
      }
      case 'job-finished':
        this.running = false;
        this.cancelling = false;
        this.status = event.status;
        this.results = uniqueOutputs([...files.entries.flatMap((e) => e.outputs), ...this.#extra]);
        break;
    }
  }
}

export const jobs = new Jobs();
