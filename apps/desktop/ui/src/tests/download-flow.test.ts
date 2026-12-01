import axe from 'axe-core';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor } from '@testing-library/svelte';
import { analysis, mergeSchema, report, rotateSchema } from './fixtures';

const ipc = vi.hoisted(() => ({
  listTools: vi.fn(),
  classifyInputs: vi.fn(),
  inspectDocument: vi.fn(),
  recentAdd: vi.fn(),
  runBatch: vi.fn(),
  cancelJob: vi.fn(),
  retryFailed: vi.fn(),
  openOutput: vi.fn(),
  revealOutput: vi.fn(),
  downloadOutputs: vi.fn(),
  getSettings: vi.fn(),
  saveSettings: vi.fn(),
  explorerStatus: vi.fn(),
  explorerTools: vi.fn(),
  componentsInstalled: vi.fn(),
  ocrLanguages: vi.fn(),
}));
const handlers = vi.hoisted(() => ({ batch: undefined as undefined | ((e: unknown) => void) }));

vi.mock('../lib/ipc/client', () => ({
  ipc,
  toAppError: (e: unknown) => e,
  onBatchEvent: (h: (e: unknown) => void) => {
    handlers.batch = h;
    return Promise.resolve(() => undefined);
  },
  onComponentProgress: () => Promise.resolve(() => undefined),
}));

import Completion from '../lib/features/queue/Completion.svelte';
import RunBar from '../lib/features/queue/RunBar.svelte';
import SettingsView from '../lib/features/settings/View.svelte';
import StatusBar from '../app/shell/StatusBar.svelte';
import { files } from '../lib/stores/files.svelte';
import { jobs } from '../lib/stores/jobs.svelte';
import { settings } from '../lib/stores/settings.svelte';
import { tools } from '../lib/stores/tools.svelte';
import type { ToolDescriptor } from '../lib/ipc/generated';

const mergeTool: ToolDescriptor = {
  id: 'merge',
  group: 'organize',
  label: 'merged',
  input_mode: 'all-together',
  options_schema: mergeSchema,
};

const rotateTool: ToolDescriptor = {
  id: 'rotate',
  group: 'edit',
  label: 'rotated',
  input_mode: 'per-file',
  options_schema: rotateSchema,
};

async function violations(): Promise<string[]> {
  const result = await axe.run(document.body, {
    rules: { 'color-contrast': { enabled: false }, region: { enabled: false } },
  });
  return result.violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.html.slice(0, 80)).join(' | ')}`);
}

beforeEach(async () => {
  vi.resetAllMocks();
  files.clear();
  jobs.stop();
  ipc.listTools.mockResolvedValue([mergeTool, rotateTool]);
  ipc.classifyInputs.mockImplementation((paths: string[]) => Promise.resolve(analysis(paths)));
  ipc.inspectDocument.mockResolvedValue(report());
  ipc.recentAdd.mockResolvedValue(undefined);
  ipc.getSettings.mockResolvedValue({
    version: 2,
    theme: 'light',
    remember_recent_files: true,
    auto_download: false,
  });
  ipc.saveSettings.mockResolvedValue(undefined);
  ipc.explorerStatus.mockResolvedValue(false);
  ipc.explorerTools.mockResolvedValue([]);
  ipc.componentsInstalled.mockResolvedValue([]);
  ipc.ocrLanguages.mockResolvedValue([]);
  await tools.load();
  await settings.load();
});

describe('download-before-save flow', () => {
  it('shows ready staged merge result first and downloads to Downloads only when requested', async () => {
    tools.select('merge');
    await files.add(['C:\\in\\a.pdf', 'C:\\in\\b.pdf']);
    ipc.runBatch.mockResolvedValue(21);
    await jobs.listen();

    const onanother = vi.fn();
    render(RunBar, { oncancel: () => undefined, onfind: () => undefined, canRun: true });
    render(Completion, { onanother });
    render(StatusBar, { showCancel: false, oncancel: () => undefined });

    const autoBox = screen.getByRole('checkbox', { name: 'Automatically download to Downloads' }) as HTMLInputElement;
    expect(autoBox.checked).toBe(false);

    await fireEvent.click(screen.getByRole('button', { name: /Run Merge PDF on 2 files/ }));
    await waitFor(() => expect(ipc.runBatch).toHaveBeenCalledOnce());
    expect((ipc.runBatch.mock.calls[0]?.[0] as { auto_download?: boolean }).auto_download).toBe(false);

    const staged = 'C:\\Temp\\staged\\job-21\\u0\\a (merged).pdf';
    const saved = 'C:\\Users\\Demo\\Downloads\\a (merged).pdf';
    handlers.batch?.({
      type: 'unit-finished',
      job: 21,
      unit: 0,
      status: 'done',
      error: null,
      saved: false,
      outputs: [{ path: staged, pages: 4, bytes: 2048 }],
    });
    handlers.batch?.({ type: 'job-finished', job: 21, status: 'completed' });

    await screen.findByText('Ready to download');
    expect(screen.getByText('a (merged).pdf')).toBeTruthy();
    expect(screen.getByText('Ready')).toBeTruthy();
    expect(screen.getByText('1 result ready to download')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Show in folder' })).toBeNull();
    expect(await violations()).toEqual([]);

    ipc.downloadOutputs.mockResolvedValue([{ source: staged, path: saved }]);
    await fireEvent.click(screen.getByRole('button', { name: 'Download' }));

    await waitFor(() => expect(ipc.downloadOutputs).toHaveBeenCalledWith([staged]));
    await screen.findByText('Saved results');
    expect(screen.getByText('In Downloads')).toBeTruthy();
    expect(screen.getByText('1 output saved')).toBeTruthy();

    ipc.revealOutput.mockResolvedValue(undefined);
    await fireEvent.click(screen.getByRole('button', { name: 'Show in folder' }));
    expect(ipc.revealOutput).toHaveBeenCalledWith(saved);

    await fireEvent.click(screen.getByRole('button', { name: 'Run another tool on result' }));
    await waitFor(() => expect(onanother).toHaveBeenCalledOnce());
    expect(files.entries.map((e) => e.path)).toEqual([saved]);
  });

  it('supports Download all for multi-file outputs and persists auto_download setting', async () => {
    tools.select('rotate');
    await files.add(['C:\\in\\a.pdf', 'C:\\in\\b.pdf']);
    ipc.runBatch.mockResolvedValue(22);
    await jobs.listen();

    render(Completion, { onanother: () => undefined });
    render(SettingsView);

    const settingBox = screen.getByRole('checkbox', { name: 'Automatically download results' }) as HTMLInputElement;
    expect(settingBox.checked).toBe(false);
    await fireEvent.click(settingBox);
    await waitFor(() =>
      expect(ipc.saveSettings).toHaveBeenCalledWith(expect.objectContaining({ auto_download: true })),
    );
    expect(await violations()).toEqual([]);

    await jobs.run(rotateTool);
    const stagedA = 'C:\\Temp\\staged\\job-22\\u0\\a (rotated).pdf';
    const stagedB = 'C:\\Temp\\staged\\job-22\\u1\\b (rotated).pdf';
    handlers.batch?.({
      type: 'unit-finished',
      job: 22,
      unit: 0,
      status: 'done',
      error: null,
      saved: false,
      outputs: [{ path: stagedA, pages: 2, bytes: 1024 }],
    });
    handlers.batch?.({
      type: 'unit-finished',
      job: 22,
      unit: 1,
      status: 'done',
      error: null,
      saved: false,
      outputs: [{ path: stagedB, pages: 2, bytes: 1024 }],
    });
    handlers.batch?.({ type: 'job-finished', job: 22, status: 'completed' });

    const downloadAll = await screen.findByRole('button', { name: 'Download all (2)' });
    ipc.downloadOutputs.mockResolvedValue([
      { source: stagedA, path: 'C:\\Users\\Demo\\Downloads\\a (rotated).pdf' },
      { source: stagedB, path: 'C:\\Users\\Demo\\Downloads\\b (rotated).pdf' },
    ]);
    await fireEvent.click(downloadAll);

    await waitFor(() => expect(ipc.downloadOutputs).toHaveBeenCalledWith([stagedA, stagedB]));
    await screen.findByText('Saved results');
  });
});
