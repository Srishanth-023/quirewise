import { t } from '../../i18n';
import { ipc, toAppError, type DownloadedOutput } from '../../ipc/client';
import type { OutputArtifact } from '../../ipc/generated';
import { toasts } from '../../stores/toasts.svelte';

/** A finished output artifact paired with its final saved location once copied to Downloads or an explicit output folder. */
export interface TrackedOutput extends OutputArtifact {
  savedPath?: string;
}

/** Converts finished job artifacts into tracked UI outputs based on whether the backend already saved them directly. */
export function toTrackedOutputs(outputs: OutputArtifact[], saved: boolean): TrackedOutput[] {
  return outputs.map((artifact) => (saved ? { ...artifact, savedPath: artifact.path } : { ...artifact }));
}

/** Applies completed Download destinations back onto the tracked output list. */
export function applyDownloads(outputs: TrackedOutput[], downloaded: DownloadedOutput[]): TrackedOutput[] {
  if (downloaded.length === 0) return outputs;
  const bySource = new Map(downloaded.map((entry) => [entry.source, entry.path]));
  let changed = false;
  const next = outputs.map((output) => {
    const savedPath = bySource.get(output.path);
    if (!savedPath || output.savedPath === savedPath) return output;
    changed = true;
    return { ...output, savedPath };
  });
  return changed ? next : outputs;
}

/** Returns the final Downloads path once saved, falling back to the staged path while waiting. */
export function effectivePath(output: TrackedOutput): string {
  return output.savedPath ?? output.path;
}

/** Lists staged artifact paths that have not yet been copied into Downloads. */
export function pendingDownloadPaths(outputs: TrackedOutput[]): string[] {
  return outputs.filter((output) => !output.savedPath).map((output) => output.path);
}

/** True while at least one finished output is still staged waiting for a Download action. */
export function hasPendingDownloads(outputs: TrackedOutput[]): boolean {
  return outputs.some((output) => !output.savedPath);
}

/** Extracts the file name from a Windows or POSIX path. */
export function baseName(path: string): string {
  return path.split(/[\\/]/).pop() ?? path;
}

/** Deduplicates tracked outputs by path while preserving order (for multi-input merge jobs). */
export function uniqueOutputs(outputs: TrackedOutput[]): TrackedOutput[] {
  const seen = new Set<string>();
  const unique: TrackedOutput[] = [];
  for (const output of outputs) {
    if (seen.has(output.path)) continue;
    seen.add(output.path);
    unique.push(output);
  }
  return unique;
}

/** Saves the requested staged outputs into Downloads and shows a status toast. */
export async function performDownload(paths: string[]): Promise<DownloadedOutput[] | null> {
  if (paths.length === 0) return [];
  try {
    const downloaded = await ipc.downloadOutputs(paths);
    if (downloaded.length === 1 && downloaded[0]) {
      toasts.info(t('result.downloadedOne', { name: baseName(downloaded[0].path) }));
    } else if (downloaded.length > 1) {
      toasts.info(t('result.downloadedMany', { count: downloaded.length }));
    }
    return downloaded;
  } catch (error) {
    toasts.error(toAppError(error));
    return null;
  }
}
