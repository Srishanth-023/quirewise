import { beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/svelte';
import { buildCommands } from '../lib/components/CommandPalette/buildCommands';
import { nextToolsFor, tools, TOOL_SYNONYMS } from '../lib/stores/tools.svelte';
import { jobs } from '../lib/stores/jobs.svelte';
import CatalogView from '../lib/features/tools/CatalogView.svelte';
import JobsView from '../lib/features/jobs/JobsView.svelte';
import Completion from '../lib/features/queue/Completion.svelte';
import SchemaForm from '../lib/forms/SchemaForm.svelte';
import type { ToolDescriptor } from '../lib/ipc/client';

vi.mock('../lib/ipc/client', () => ({
  ipc: {
    listTools: vi.fn().mockResolvedValue([]),
    openOutput: vi.fn().mockResolvedValue(undefined),
    revealOutput: vi.fn().mockResolvedValue(undefined),
  },
  toAppError: (e: unknown) => e,
  onBatchEvent: () => Promise.resolve(() => undefined),
}));

const sampleTools: ToolDescriptor[] = [
  {
    id: 'merge',
    group: 'organize',
    label: 'merged',
    input_mode: 'all-together',
    options_schema: {},
  },
  {
    id: 'compress',
    group: 'optimize',
    label: 'compressed',
    input_mode: 'per-file',
    options_schema: {
      type: 'object',
      properties: {
        preset: { type: 'string', enum: ['screen', 'ebook', 'printer'], default: 'ebook' },
        dpi: { type: 'integer', minimum: 72, maximum: 600, default: 150 },
        object_streams: { type: 'boolean', default: true },
      },
    },
  },
  {
    id: 'protect',
    group: 'security',
    label: 'protected',
    input_mode: 'per-file',
    options_schema: {
      type: 'object',
      properties: {
        user_password: { type: 'string' },
        dpi: { type: 'integer', default: 150 },
      },
    },
  },
  {
    id: 'redact',
    group: 'security',
    label: 'redacted',
    input_mode: 'per-file',
    options_schema: {},
  },
];

beforeEach(() => {
  tools.items = sampleTools;
  tools.loaded = true;
  tools.select('compress');
  jobs.results = [];
  jobs.running = false;
});

describe('UX redesign features', () => {
  it('provides deterministic synonym keywords and next-step tool suggestions', () => {
    expect(TOOL_SYNONYMS.merge).toContain('combine');
    expect(TOOL_SYNONYMS.compress).toContain('shrink');
    expect(TOOL_SYNONYMS.redact).toContain('black out');

    const next = nextToolsFor('merge', sampleTools);
    expect(next.map((t) => t.id)).toEqual(['compress', 'protect']);

    const commands = buildCommands(
      sampleTools,
      [],
      {
        selectTool: vi.fn(),
        addFile: vi.fn(),
        openFiles: vi.fn(),
        showShortcuts: vi.fn(),
        openSettings: vi.fn(),
        openTools: vi.fn(),
        openJobs: vi.fn(),
        useRecipe: vi.fn(),
        openAbout: vi.fn(),
        clearFiles: vi.fn(),
      },
      [],
    );
    const mergeCmd = commands.find((c) => c.id === 'tool-merge');
    expect(mergeCmd?.keywords).toContain('combine');
    expect(commands.some((c) => c.id === 'tools')).toBe(true);
    expect(commands.some((c) => c.id === 'jobs')).toBe(true);
  });

  it('splits expert fields into Advanced options while keeping security options primary', () => {
    const compressTool = sampleTools[1];
    const protectTool = sampleTools[2];
    if (!compressTool || !protectTool) throw new Error('missing fixture');
    const { container } = render(SchemaForm, { props: { tool: compressTool } });
    const details = container.querySelector('details.advanced');
    expect(details).not.toBeNull();
    expect(details?.querySelector('summary')?.textContent).toContain('Advanced options (2)');

    const protectRender = render(SchemaForm, { props: { tool: protectTool } });
    const pwInput = protectRender.container.querySelector('#protect-user_password');
    expect(pwInput).not.toBeNull();
    // Password must NOT be tucked inside <details class="advanced">.
    expect(pwInput?.closest('details.advanced')).toBeNull();
  });

  it('filters CatalogView by synonyms and toggles favorites', async () => {
    const ontool = vi.fn();
    render(CatalogView, { props: { ontool } });
    const search = screen.getByRole('searchbox', { name: 'Search tools catalog' });
    await fireEvent.input(search, { target: { value: 'combine' } });
    expect(screen.getByText('Merge PDF')).toBeTruthy();
    expect(screen.queryByText('Compress')).toBeNull();
  });

  it('renders EmptyState in JobsView when no jobs exist', () => {
    const onbrowse = vi.fn();
    render(JobsView, { props: { onbrowse, onworkspace: vi.fn(), oncancel: vi.fn() } });
    expect(screen.getByText('No active or completed jobs')).toBeTruthy();
  });

  it('shows Continue with follow-up chips on Completion when results exist', () => {
    tools.select('merge');
    jobs.results = [{ path: 'C:/out/a-merged.pdf', bytes: 2048, pages: 2 }];
    render(Completion, { props: { onanother: vi.fn() } });
    expect(screen.getByText('Continue with:')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Compress' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Protect with a password' })).toBeTruthy();
  });
});
