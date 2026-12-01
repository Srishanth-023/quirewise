<script lang="ts">
  import { t } from '../../lib/i18n';
  import Icon from '../../lib/components/Icon.svelte';
  import { tools, toolCategory, toolName } from '../../lib/stores/tools.svelte';
  import type { Route } from './Nav.svelte';

  interface Props {
    route: Route;
    navOpen: boolean;
    ontoggle: () => void;
    onsearch: () => void;
  }

  let { route, navOpen, ontoggle, onsearch }: Props = $props();
  const tool = $derived(route === 'home' ? tools.selected : undefined);
  const area = $derived(tool ? t(`tools.group.${toolCategory(tool)}`) : t('nav.workspace'));
</script>

<header class="toolbar">
  <button type="button" class="menu" aria-label={t('nav.label')} aria-controls="app-navigation"
    aria-expanded={navOpen} onclick={ontoggle}><Icon name="list" size={20} /></button>
  <div class="location">
    <span>{area}</span>
    <span aria-hidden="true">/</span>
    <strong>{tool ? toolName(tool) : t(`nav.${route}`)}</strong>
  </div>
  <button type="button" class="search" onclick={onsearch} aria-keyshortcuts="Control+k" aria-label={t('nav.search')}>
    <Icon name="magnifying-glass" /> <span>{t('nav.search')}</span> <kbd>Ctrl+K</kbd>
  </button>
</header>

<style>
  .toolbar {
    grid-area: toolbar;
    display: flex;
    align-items: center;
    gap: var(--space-4);
    min-height: 60px;
    padding: var(--space-3) var(--workspace-gutter);
    border-block-end: 1px solid var(--border);
    background: var(--surface);
  }
  .location { display: flex; align-items: center; gap: var(--space-3); min-width: 0; color: var(--text-muted); }
  strong { color: var(--text); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 600; }
  button {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    min-height: 34px;
    padding: var(--space-2) var(--space-3);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-control);
    background: var(--surface);
  }
  button:hover { background: var(--surface-2); }
  .menu { display: none; }
  .search { margin-inline-start: auto; flex: none; }
  kbd {
    padding: var(--space-1) var(--space-2);
    background: var(--surface-2);
    border: 1px solid var(--border);
    border-radius: var(--radius-control);
    color: var(--text-muted);
    font-size: var(--text-xs);
  }
  @media (max-width: 719px) {
    .menu { display: flex; }
  }
  @media (max-width: 520px) {
    .search span, kbd, .location span { display: none; }
  }
</style>
