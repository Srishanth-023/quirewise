import { ipc, toAppError, type ToolDescriptor } from '../ipc/client';
import { t, tDynamic } from '../i18n';
import type { ToolGroup, ToolId } from '../ipc/generated';
import { toasts } from './toasts.svelte';

/** Display name for a tool: its i18n entry when there is one, otherwise its label. */
export function toolName(tool: ToolDescriptor): string {
  return tDynamic(`tool.${tool.id}`, tool.label);
}

const categories = [
  'organize', 'split', 'edit', 'layout', 'scan', 'optimize', 'convert-to-pdf',
  'convert-from-pdf', 'forms', 'security', 'validation', 'intelligence',
] as const satisfies readonly (ToolGroup | 'split' | 'layout' | 'scan')[];

export type Category = (typeof categories)[number];

const placements: Partial<Record<ToolId, Category>> = {
  'split-ranges': 'split', 'split-every-n': 'split', 'split-by-bookmarks': 'split',
  'split-in-half': 'split', 'split-by-size': 'split', 'split-by-text': 'split', 'extract-pages': 'split',
  rotate: 'layout', crop: 'layout', resize: 'layout', flip: 'layout', 'n-up': 'layout',
  'page-numbers': 'layout', 'header-footer': 'layout', bates: 'layout', 'page-labels': 'layout',
  'scan-to-pdf': 'scan', ocr: 'scan', deskew: 'scan',
  'digital-sign': 'forms', 'verify-signatures': 'forms', compare: 'validation',
};

/** Deterministic task synonyms for instant local discovery and Ctrl+K ranking. */
export const TOOL_SYNONYMS: Record<string, string> = {
  merge: 'combine join append concatenate pages',
  organize: 'reorder rearrange pages sort move delete',
  'split-ranges': 'divide separate extract pages range',
  'extract-pages': 'pull keep subset pages',
  'remove-pages': 'delete drop strip pages',
  compress: 'shrink reduce smaller size optimize mb kb',
  redact: 'black out censor hide remove sensitive text pii',
  protect: 'encrypt password lock secure restrict',
  unlock: 'decrypt remove password unprotect',
  ocr: 'recognize text searchable scan tesseract',
  'scan-to-pdf': 'camera scanner digitize paper',
  'digital-sign': 'certificate pfx cryptographic signature',
  'verify-signatures': 'check validate certificate signature trust',
  'pdf-to-word': 'docx export document',
  'pdf-to-excel': 'xlsx spreadsheet table',
  'pdf-to-powerpoint': 'pptx slides',
  'pdf-to-markdown': 'md plain text notes',
  'html-to-pdf': 'web page render',
  'images-to-pdf': 'jpg png photo picture combine',
  'pdf-to-images': 'export png jpg rasterize',
  sanitize: 'clean strip metadata javascript hidden',
  watermark: 'stamp overlay confidential draft',
  'page-numbers': 'pagination numbering footer',
};

/** Deterministic next-step recommendations after a tool completes. */
export function nextToolsFor(toolId: string | null | undefined, available: ToolDescriptor[]): ToolDescriptor[] {
  const map: Record<string, string[]> = {
    merge: ['organize', 'compress', 'protect', 'page-numbers'],
    ocr: ['compress', 'pdf-to-word', 'redact', 'protect'],
    'scan-to-pdf': ['ocr', 'deskew', 'compress', 'protect'],
    'images-to-pdf': ['ocr', 'compress', 'organize', 'protect'],
    compress: ['protect', 'watermark', 'digital-sign', 'pdf-to-images'],
    redact: ['sanitize', 'compress', 'protect', 'digital-sign'],
    unlock: ['organize', 'edit-pdf', 'compress', 'redact'],
    'extract-pages': ['compress', 'protect', 'watermark'],
    'remove-pages': ['compress', 'page-numbers', 'protect'],
    rotate: ['compress', 'crop', 'protect'],
    'html-to-pdf': ['compress', 'protect', 'watermark'],
  };
  const wanted = (toolId && map[toolId]) || ['compress', 'organize', 'protect', 'ocr'];
  return wanted
    .filter((id) => id !== toolId)
    .flatMap((id) => {
      const match = available.find((t) => t.id === id);
      return match ? [match] : [];
    });
}

function readIdList(key: string): string[] {
  try {
    const raw = globalThis.localStorage?.getItem(key);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.filter((x): x is string => typeof x === 'string') : [];
  } catch {
    return [];
  }
}

function writeIdList(key: string, values: string[]): void {
  try {
    globalThis.localStorage?.setItem(key, JSON.stringify(values));
  } catch {
    // Ignore storage quota or SSR-like environments.
  }
}

/** The sidebar category reflects the user's task while IPC retains its registry groups. */
export function toolCategory(tool: ToolDescriptor): Category {
  return placements[tool.id] ?? tool.group;
}

/** The tool registry as the UI sees it. Only tools registered by the backend are offered. */
class Tools {
  items = $state<ToolDescriptor[]>([]);
  loaded = $state(false);
  loadFailed = $state(false);
  current = $state<string | null>(null);
  favorites = $state<string[]>(readIdList('quirewise.favorites'));
  recentIds = $state<string[]>(readIdList('quirewise.recentTools'));

  async load(): Promise<void> {
    this.loaded = false;
    this.loadFailed = false;
    try {
      this.items = await ipc.listTools();
    } catch (error) {
      this.loadFailed = true;
      toasts.error(toAppError(error));
    } finally {
      this.loaded = true;
    }
  }

  get selected(): ToolDescriptor | undefined {
    return this.items.find((t) => t.id === this.current);
  }

  get favoriteTools(): ToolDescriptor[] {
    return this.favorites.flatMap((id) => {
      const found = this.items.find((t) => t.id === id);
      return found ? [found] : [];
    });
  }

  get recentTools(): ToolDescriptor[] {
    return this.recentIds.flatMap((id) => {
      const found = this.items.find((t) => t.id === id);
      return found ? [found] : [];
    });
  }

  toggleFavorite(id: string): void {
    const exists = this.favorites.includes(id);
    this.favorites = exists ? this.favorites.filter((x) => x !== id) : [id, ...this.favorites].slice(0, 12);
    writeIdList('quirewise.favorites', this.favorites);
  }

  isFavorite(id: string): boolean {
    return this.favorites.includes(id);
  }

  select(id: string | null): void {
    this.current = id;
    if (id) {
      this.recentIds = [id, ...this.recentIds.filter((x) => x !== id)].slice(0, 8);
      writeIdList('quirewise.recentTools', this.recentIds);
    }
  }

  /** Matches every word in the tool's name, category, id, or synonyms regardless of word order. */
  search(query: string): ToolDescriptor[] {
    const words = query.toLowerCase().split(/\s+/).filter(Boolean);
    if (words.length === 0) return this.items;
    return this.items.filter((tool) => {
      const syn = TOOL_SYNONYMS[tool.id] ?? '';
      const text = `${toolName(tool)} ${t(`tools.group.${toolCategory(tool)}`)} ${tool.id} ${syn}`.toLowerCase();
      return words.every((word) => text.includes(word));
    });
  }

  /** The sidebar order is fixed, including when search filters the tool list. */
  grouped(items: ToolDescriptor[] = this.items): { group: Category; tools: ToolDescriptor[] }[] {
    return categories
      .map((group) => ({ group, tools: items.filter((tool) => toolCategory(tool) === group) }))
      .filter((category) => category.tools.length > 0);
  }
}

export const tools = new Tools();
