<script lang="ts">
  import { t } from '../../lib/i18n';
  import Icon from '../../lib/components/Icon.svelte';
  import { jobs } from '../../lib/stores/jobs.svelte';
  import { settings } from '../../lib/stores/settings.svelte';
  import { tools, toolCategory, toolName } from '../../lib/stores/tools.svelte';
  import type { Route } from './Nav.svelte';

  interface Props {
    route: Route;
    navOpen: boolean;
    ontoggle: () => void;
    onsearch: () => void;
    onroute?: (route: Route) => void;
  }

  let { route, navOpen, ontoggle, onsearch, onroute }: Props = $props();
  const tool = $derived(route === 'home' ? tools.selected : undefined);
  const area = $derived(tool ? t(`tools.group.${toolCategory(tool)}`) : t('nav.workspace'));
  const isDark = $derived(settings.value?.theme === 'dark');

  function toggleTheme(): void {
    const next = isDark ? 'light' : 'dark';
    void settings.update({ theme: next });
  }
</script>

<header class="toolbar">
  <button type="button" class="menu" aria-label={t('nav.label')} aria-controls="app-navigation"
    aria-expanded={navOpen} onclick={ontoggle}><Icon name="list" size={20} /></button>
  <div class="location">
    <span>{area}</span>
    <span aria-hidden="true">/</span>
    <strong>{tool ? toolName(tool) : t(`nav.${route}`)}</strong>
  </div>
  <div class="right-actions">
    <span class="local-chip" title="All PDF processing stays locally on this device">Local</span>
    {#if onroute && (jobs.running || jobs.results.length > 0)}
      <button type="button" class="job-chip" onclick={() => onroute('jobs')}>
        {jobs.running ? 'Processing…' : `${jobs.results.length} ready`}
      </button>
    {/if}
    {#if settings.value}
      <button type="button" class="theme-btn" onclick={toggleTheme} aria-label={isDark ? 'Switch to light theme' : 'Switch to dark theme'}>
        {isDark ? 'Light' : 'Dark'}
      </button>
    {/if}
    <button type="button" class="search" onclick={onsearch} aria-keyshortcuts="Control+k" aria-label={t('nav.search')}>
      <Icon name="magnifying-glass" /> <span>{t('nav.search')}</span> <kbd>Ctrl+K</kbd>
    </button>
  </div>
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
  .right-actions {
    margin-inline-start: auto;
    display: flex;
    align-items: center;
    gap: var(--space-2);
    flex: none;
  }
  .local-chip {
    display: inline-flex;
    align-items: center;
    gap: var(--space-2);
    padding: 4px var(--space-3);
    border-radius: var(--radius-pill);
    background: var(--local-badge-bg);
    color: var(--local-badge-text);
    font-size: var(--text-xs);
    font-weight: 600;
  }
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
  .job-chip {
    border-color: var(--accent);
    background: var(--selection);
    color: var(--accent);
    font-size: var(--text-xs);
    font-weight: 600;
  }
  .theme-btn {
    font-size: var(--text-xs);
    color: var(--text-secondary);
  }
  .menu { display: none; }
  .search { flex: none; }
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
  @media (max-width: 640px) {
    .local-chip { display: none; }
  }
  @media (max-width: 520px) {
    .search span, kbd, .location span { display: none; }
  }
</style>
