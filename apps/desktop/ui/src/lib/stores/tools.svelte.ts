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

type Category = (typeof categories)[number];

const placements: Partial<Record<ToolId, Category>> = {
  'split-ranges': 'split', 'split-every-n': 'split', 'split-by-bookmarks': 'split',
  'split-in-half': 'split', 'split-by-size': 'split', 'split-by-text': 'split', 'extract-pages': 'split',
  rotate: 'layout', crop: 'layout', resize: 'layout', flip: 'layout', 'n-up': 'layout',
  'page-numbers': 'layout', 'header-footer': 'layout', bates: 'layout', 'page-labels': 'layout',
  'scan-to-pdf': 'scan', ocr: 'scan', deskew: 'scan',
  'digital-sign': 'forms', 'verify-signatures': 'forms', compare: 'validation',
};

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

  select(id: string | null): void {
    this.current = id;
  }

  /** Matches every word in the tool's name or category, regardless of word order. */
  search(query: string): ToolDescriptor[] {
    const words = query.toLowerCase().split(/\s+/).filter(Boolean);
    if (words.length === 0) return this.items;
    return this.items.filter((tool) => {
      const text = `${toolName(tool)} ${t(`tools.group.${toolCategory(tool)}`)} ${tool.id}`.toLowerCase();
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
