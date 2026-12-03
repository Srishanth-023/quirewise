// Development-only stand-in for the Tauri IPC, so the UI can be worked on in a plain browser.
// It is imported behind `import.meta.env.DEV` in main.ts and never reaches a production build.
// Page images are a real PDFium render (made with `qw thumbnail`), not drawn art.
import samplePage from './sample-page.png?inline';
import type { BatchEvent, Settings } from '../lib/ipc/generated';
import {
  byTextSchema,
  everyNSchema,
  mergeSchema,
  organizeSchema,
  rotateSchema,
} from '../tests/fixtures';

type Handler = (message: { event: string; id: number; payload: unknown }) => void;

const listeners = new Map<string, Map<number, Handler>>();
const callbacks = new Map<number, Handler>();
let nextCallback = 1;
let nextJob = 1;
let mockSettings: Settings = {
  version: 2,
  theme: 'light',
  remember_recent_files: true,
  auto_download: false,
};

function emit(event: string, payload: unknown): void {
  for (const [id, handler] of listeners.get(event) ?? []) handler({ event, id, payload });
}

const sampleBase64 = samplePage.slice(samplePage.indexOf(',') + 1);

const report = (name: string, locked: boolean) => ({
  file_size: 184_320,
  locked,
  pdf_version: locked ? null : '1.7',
  page_count: locked ? 0 : 12,
  pages: locked
    ? []
    : Array.from({ length: 12 }, (_, i) => ({ number: i + 1, width_pt: 612, height_pt: 792, rotation: 0 })),
  fonts: locked ? [] : [{ name: 'Helvetica', embedded: false }, { name: 'ABCDEE+Calibri', embedded: true }],
  images: { count: locked ? 0 : 4, min_dpi: 96, max_dpi: 300, scanned_pages: locked ? 0 : 12 },
  encryption: locked ? { method: 'AES-256', key_bits: 256, revision: 6 } : null,
  permissions: locked
    ? { print: true, copy: false, modify: false, annotate: true, fill_forms: true, assemble: false }
    : null,
  signature_count: 0,
  has_forms: false,
  has_javascript: false,
  pdfa_claim: name.includes('archive') ? 'PDF/A-2b' : null,
  has_text_layer: true,
  embedded_files: 0,
  size_breakdown: { images: 90_000, fonts: 30_000, content: 40_000, other: 24_320 },
  suggestions: locked ? ['unlock'] : [],
});

/** Tool list for the browser preview, with the same schema shapes the core produces. */
const previewTools = [
  { id: 'merge', group: 'organize', label: 'merged', input_mode: 'all-together', options_schema: mergeSchema },
  { id: 'split-every-n', group: 'organize', label: 'part', input_mode: 'per-file', options_schema: everyNSchema },
  { id: 'rotate', group: 'edit', label: 'rotated', input_mode: 'per-file', options_schema: rotateSchema },
  { id: 'organize', group: 'organize', label: 'organized', input_mode: 'all-together', options_schema: organizeSchema },
  { id: 'split-by-text', group: 'organize', label: 'part', input_mode: 'per-file', options_schema: byTextSchema },
  { id: 'split-ranges', group: 'organize', label: 'part', input_mode: 'per-file', options_schema: {} },
  { id: 'compress', group: 'optimize', label: 'compressed', input_mode: 'per-file', options_schema: {} },
  { id: 'images-to-pdf', group: 'convert-to-pdf', label: 'converted', input_mode: 'all-together', options_schema: {} },
  { id: 'scan-to-pdf', group: 'convert-to-pdf', label: 'scanned', input_mode: 'all-together', options_schema: {} },
];

/** Handles every command the UI sends. Unknown commands fail loudly so gaps are noticed. */
async function invoke(cmd: string, args: Record<string, unknown> = {}): Promise<unknown> {
  switch (cmd) {
    case 'app_version':
      return '0.1.0';
    case 'list_tools':
      return new URLSearchParams(location.search).has('emptyTools') ? [] : previewTools;
    case 'pick_paths':
      return args.kind === 'image' ? ['C:/Docs/logo.png'] : ['C:/Docs/notes.txt'];
    case 'components_installed':
    case 'recipes_list':
    case 'recipe_roles':
    case 'explorer_tools':
      return [];
    case 'components_available':
      return [
        {
          id: 'libreoffice',
          version: '25.2.1',
          arch: 'x64',
          url: 'https://components.invalid/libreoffice.zip',
          size: 330 * 1024 * 1024,
          sha256: 'a'.repeat(64),
        },
      ];
    case 'component_install':
    case 'component_import':
      return {
        id: 'libreoffice',
        version: '25.2.1',
        arch: 'x64',
        url: 'https://components.invalid/libreoffice.zip',
        size: 330 * 1024 * 1024,
        sha256: 'a'.repeat(64),
      };
    case 'component_remove':
      return null;
    case 'pick_files':
      return ['C:\\Docs\\report.pdf', 'C:\\Docs\\locked.pdf'];
    case 'classify_inputs':
      return {
        files: (args.paths as string[]).map((path) => ({
          path,
          name: path.split('\\').pop(),
          kind: 'pdf',
          error: null,
          modified: 1_700_000_000 + path.length,
        })),
        suggestions: (args.paths as string[]).length > 1 ? ['merge'] : [],
      };
    case 'inspect_document': {
      const path = String(args.path);
      const locked = path.includes('locked');
      if (locked && args.password === 'open') return report(path, false);
      if (locked && args.password) {
        throw { code: 'QW-PDF-WRONG-PASSWORD', message: 'The password is not correct. Check it and try again.' };
      }
      return report(path, locked);
    }
    case 'render_thumbnail':
      if (String(args.path).includes('locked') && args.password !== 'open') {
        throw { code: 'QW-PDF-ENCRYPTED', message: 'This file is password protected.' };
      }
      return { width: 232, height: 300, page_count: 12, png: sampleBase64 };
    case 'recent_list':
      return [
        { path: 'C:\\Docs\\report.pdf', name: 'report.pdf', opened_at: 1 },
        { path: 'C:\\Docs\\archive.pdf', name: 'archive.pdf', opened_at: 2 },
      ];
    case 'recent_add':
    case 'recent_clear':
    case 'save_settings':
      mockSettings = { ...mockSettings, ...(args.settings as Settings) };
      return null;
    case 'retry_failed':
      return null;
    case 'get_settings':
      return mockSettings;
    case 'scan_available':
    case 'explorer_status':
      return false;
    case 'take_launch':
      return { files: [], tool: null };
    case 'ai_catalog':
      return { default_model: '', default_ollama_url: '', languages: [], models: [] };
    case 'run_batch': {
      const job = nextJob++;
      const req = args.request as { inputs: { path: string }[]; auto_download?: boolean | null };
      const inputs = req.inputs;
      const saved = req.auto_download ?? mockSettings.auto_download ?? false;
      inputs.forEach((input, unit) => {
        let done = 0;
        const timer = setInterval(() => {
          done += 3;
          emit('batch', { type: 'progress', job, unit, done, total: 12 } satisfies BatchEvent);
          if (done >= 12) {
            clearInterval(timer);
            const name = (input.path.split(/[\\/]/).pop() ?? 'output.pdf').replace('.pdf', ' (rotated).pdf');
            const outPath = saved
              ? `C:\\Users\\Demo\\Downloads\\${name}`
              : `C:\\Users\\Demo\\AppData\\Local\\Temp\\Quirewise\\staged\\job-${job}\\u${unit}\\${name}`;
            emit('batch', {
              type: 'unit-finished',
              job,
              unit,
              status: 'done',
              error: null,
              saved,
              outputs: [{ path: outPath, pages: 12, bytes: 1 }],
            } satisfies BatchEvent);
            if (unit === inputs.length - 1) {
              setTimeout(() => emit('batch', { type: 'job-finished', job, status: 'completed' } satisfies BatchEvent), 50);
            }
          }
        }, 250);
      });
      return job;
    }
    case 'download_outputs': {
      const paths = (args.paths as string[]) ?? [];
      return paths.map((source) => ({
        source,
        path: `C:\\Users\\Demo\\Downloads\\${source.split(/[\\/]/).pop() ?? 'output.pdf'}`,
      }));
    }
    case 'cancel_job':
      return true;
    case 'open_output':
    case 'reveal_output':
      return null;
    case 'plugin:event|listen': {
      const { event, handler } = args as { event: string; handler: number };
      const bucket = listeners.get(event) ?? new Map<number, Handler>();
      const fn = callbacks.get(handler);
      if (fn) bucket.set(handler, fn);
      listeners.set(event, bucket);
      return handler;
    }
    case 'plugin:event|unlisten':
      return null;
    default:
      throw { code: 'QW-INTERNAL', message: `mockTauri: unhandled command ${cmd}` };
  }
}

/** Installs the fake Tauri internals on `window`. */
export function installMockTauri(): void {
  const w = window as unknown as Record<string, unknown>;
  w.__TAURI_INTERNALS__ = {
    invoke,
    transformCallback(callback: Handler): number {
      const id = nextCallback++;
      callbacks.set(id, callback);
      return id;
    },
    unregisterCallback(id: number): void {
      callbacks.delete(id);
    },
    convertFileSrc: (path: string) => path,
    metadata: { currentWindow: { label: 'main' }, currentWebview: { label: 'main', windowLabel: 'main' } },
  };
  w.__TAURI_EVENT_PLUGIN_INTERNALS__ = { unregisterListener: () => undefined };
}
