import { t } from '../../i18n';
import type { RecentFile, Recipe, ToolDescriptor } from '../../ipc/client';
import { TOOL_SYNONYMS, toolCategory, toolName } from '../../stores/tools.svelte';
import type { Command } from './commands';

/** What the palette can do, supplied by the app shell. */
export interface PaletteActions {
  selectTool: (id: string) => void;
  addFile: (path: string) => void;
  openFiles: () => void;
  showShortcuts: () => void;
  openSettings: () => void;
  openTools?: () => void;
  openJobs?: () => void;
  useRecipe: (id: string) => void;
  openAbout: () => void;
  clearFiles: () => void;
}

/** Builds the palette entries: every registered tool, recent files, recipes, and app actions. */
export function buildCommands(
  tools: ToolDescriptor[],
  recent: RecentFile[],
  actions: PaletteActions,
  recipes: Recipe[] = [],
): Command[] {
  return [
    ...tools.map(
      (tool): Command => ({
        id: `tool-${tool.id}`,
        group: 'tools',
        label: toolName(tool),
        hint: t(`tools.group.${toolCategory(tool)}`),
        keywords: `${tool.id} ${t(`tools.group.${toolCategory(tool)}`)} ${TOOL_SYNONYMS[tool.id] ?? ''}`,
        run: () => actions.selectTool(tool.id),
      }),
    ),
    ...recipes.map(
      (recipe): Command => ({
        id: `recipe-${recipe.id}`,
        group: 'recipes',
        label: recipe.name,
        keywords: 'pipeline workflow automation',
        run: () => actions.useRecipe(recipe.id ?? ''),
      }),
    ),
    ...recent.slice(0, 10).map(
      (file): Command => ({
        id: `recent-${file.path}`,
        group: 'files',
        label: file.name,
        hint: file.path,
        keywords: 'recent pdf document',
        run: () => actions.addFile(file.path),
      }),
    ),
    { id: 'open', group: 'actions', label: t('action.open'), hint: 'Ctrl+O', keywords: 'add import pdf', run: actions.openFiles },
    ...(actions.openTools
      ? [{ id: 'tools', group: 'actions' as const, label: 'Browse Tools Catalog', keywords: 'all capabilities directory', run: actions.openTools }]
      : []),
    ...(actions.openJobs
      ? [{ id: 'jobs', group: 'actions' as const, label: 'View Processing Jobs', keywords: 'queue history status progress', run: actions.openJobs }]
      : []),
    { id: 'shortcuts', group: 'actions', label: t('action.shortcuts'), hint: 'F1 / ?', keywords: 'keyboard hotkeys help', run: actions.showShortcuts },
    { id: 'settings', group: 'actions', label: t('action.settings'), keywords: 'preferences theme dark light privacy', run: actions.openSettings },
    { id: 'about', group: 'actions', label: t('action.about'), keywords: 'version license offline', run: actions.openAbout },
    { id: 'clear', group: 'actions', label: t('action.clearFiles'), keywords: 'close remove all reset', run: actions.clearFiles },
  ];
}
