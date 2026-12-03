<script module lang="ts">
  export type Route = 'home' | 'tools' | 'jobs' | 'recipes' | 'settings' | 'about' | 'license' | 'privacy' | 'terms';
</script>

<script lang="ts">
  import { t } from '../../lib/i18n';
  import Icon from '../../lib/components/Icon.svelte';
  import { jobs } from '../../lib/stores/jobs.svelte';
  import { tools, toolCategory, toolName } from '../../lib/stores/tools.svelte';

  interface Props {
    route: Route;
    open: boolean;
    onroute: (route: Route) => void;
    ontool: (id: string) => void;
  }

  let { route, open, onroute, ontool }: Props = $props();
  let query = $state('');
  let openGroup = $state<string | null>(null);
  const filtering = $derived(query.trim().length > 0);
  const matches = $derived(tools.grouped(tools.search(query)));
  const activeTool = $derived(route === 'home' ? tools.selected : undefined);

  $effect(() => {
    if (activeTool) openGroup = toolCategory(activeTool);
  });

  const primary = [
    { route: 'home', icon: 'house' },
    { route: 'tools', icon: 'sliders-horizontal' },
    { route: 'jobs', icon: 'play' },
    { route: 'recipes', icon: 'flow-arrow' },
  ] as const;
  const appLinks = [
    { route: 'settings', icon: 'gear' },
    { route: 'about', icon: 'info' },
  ] as const;
  const legal = ['license', 'privacy', 'terms'] as const;
</script>

<nav id="app-navigation" class="nav" class:open aria-label={t('nav.label')}>
  <div class="top">
    <div class="brand"><span><Icon name="file-pdf" size={20} /></span>{t('app.name')}</div>
    <ul class="links">
      {#each primary as link (link.route)}
        <li>
          <button type="button" aria-current={route === link.route && !activeTool ? 'page' : undefined} onclick={() => onroute(link.route)}>
            <Icon name={link.icon} />
            <span class="nav-label">{t(`nav.${link.route}`)}</span>
            {#if link.route === 'jobs' && (jobs.running || jobs.results.length > 0)}
              <span class="nav-count mono">{jobs.running ? '1' : jobs.results.length}</span>
            {/if}
          </button>
        </li>
      {/each}
    </ul>
  </div>

  <section class="tools" aria-labelledby="tool-categories">
    <div class="tools-head">
      <h2 id="tool-categories">{t('nav.tools')}</h2>
      <label class="search">
        <Icon name="magnifying-glass" />
        <input type="search" bind:value={query} placeholder={t('tools.search')} aria-label={t('tools.search')} />
      </label>
    </div>

    <div class="category-list">
      {#if !tools.loaded}
        <p role="status">{t('tools.loading')}</p>
      {:else if tools.loadFailed}
        <p>{t('tools.loadFailed')}</p>
        <button type="button" onclick={() => void tools.load()}>{t('tools.retry')}</button>
      {:else if tools.items.length === 0}
        <p>{t('tools.noneRegistered')}</p>
      {:else if matches.length === 0}
        <p role="status">{t('tools.noMatch')}</p>
      {/if}
      {#each matches as { group, tools: groupTools } (group)}
        {@const expanded = filtering || openGroup === group}
        <h3>
          {#if filtering}
            {t(`tools.group.${group}`)}
          {:else}
            <button type="button" class="category" aria-expanded={expanded} aria-controls={`category-${group}`}
              onclick={() => (openGroup = expanded ? null : group)}>
              {t(`tools.group.${group}`)}
              <Icon name={expanded ? 'caret-down' : 'caret-right'} />
            </button>
          {/if}
        </h3>
        <ul id={`category-${group}`} class="tool-list" hidden={!expanded}>
          {#if expanded}
            {#each groupTools as tool (tool.id)}
              <li>
                <button type="button" aria-current={activeTool?.id === tool.id ? 'page' : undefined}
                  onclick={() => ontool(tool.id)}>
                  {toolName(tool)}
                </button>
              </li>
            {/each}
          {/if}
        </ul>
      {/each}
    </div>
  </section>

  <div class="footer">
    <ul class="links">
      {#each appLinks as link (link.route)}
        <li>
          <button type="button" aria-current={route === link.route ? 'page' : undefined} onclick={() => onroute(link.route)}>
            <Icon name={link.icon} /> {t(`nav.${link.route}`)}
          </button>
        </li>
      {/each}
    </ul>
    <ul class="legal">
      {#each legal as link (link)}
        <li><button type="button" aria-current={route === link ? 'page' : undefined} onclick={() => onroute(link)}>{t(`nav.${link}`)}</button></li>
      {/each}
    </ul>
  </div>
</nav>

<style>
  .nav {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    grid-template-rows: auto minmax(0, 1fr) auto;
    min-width: 0;
    min-height: 0;
    background: var(--surface);
    border-inline-end: 1px solid var(--border);
  }
  .top, .footer, .tools-head { padding: var(--space-4) var(--space-5); }
  .brand, .links button, .search, .category, .legal { display: flex; align-items: center; gap: var(--space-3); }
  .nav-label { flex: 1; }
  .nav-count {
    min-width: 22px;
    padding: 2px 7px;
    border-radius: var(--radius-pill);
    background: var(--selection);
    color: var(--accent);
    font-size: var(--text-xs);
    font-weight: 600;
    text-align: center;
  }
  .brand { margin: var(--space-2) 0 var(--space-5); gap: var(--space-4); font-size: var(--text-lg); font-weight: 600; }
  .brand span {
    display: grid;
    place-items: center;
    width: 36px;
    height: 36px;
    border-radius: var(--radius-panel);
    background: var(--accent);
    color: var(--on-accent);
  }
  .tools, .footer { border-block-start: 1px solid var(--border); }
  .tools { display: grid; grid-template: auto minmax(0, 1fr) / minmax(0, 1fr); min-height: 0; min-width: 0; }
  .category-list { overflow: auto; padding: 0 var(--space-5) var(--space-4); scrollbar-width: thin; }
  .category-list p { margin: var(--space-3); color: var(--text-muted); font-size: var(--text-sm); }
  h2 { margin: 0 0 var(--space-3); font-size: var(--text-sm); }
  h3 { margin: 0; font-size: var(--text-base); }
  h3:not(:has(button)) { margin: var(--space-3) var(--space-3) var(--space-2); color: var(--text-muted); font-size: var(--text-xs); }
  .search {
    padding: 0 var(--space-3);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-control);
    color: var(--text-muted);
  }
  input { flex: 1; min-width: 0; min-height: 32px; padding: 0; border: 0; background: transparent; color: var(--text); }
  .search:focus-within { outline: var(--focus-ring-width) solid var(--focus); outline-offset: var(--focus-ring-offset); }
  input:focus-visible { outline: none; }
  ul { list-style: none; margin: 0; padding: 0; }
  button {
    width: 100%;
    min-height: 34px;
    padding: var(--space-2) var(--space-3);
    border: 1px solid transparent;
    border-radius: var(--radius-control);
    background: transparent;
    text-align: start;
  }
  button:focus-visible { outline-offset: -2px; }
  button:hover, .category[aria-expanded='true'] { background: var(--surface-2); }
  button[aria-current='page'] { background: var(--selection); color: var(--accent); font-weight: 600; }
  .category { justify-content: space-between; font-weight: 500; }
  .tool-list { padding-inline-start: var(--space-3); }
  .tool-list button { font-size: var(--text-sm); }
  .legal { flex-wrap: wrap; gap: var(--space-1); margin-block-start: var(--space-2); }
  .legal button { min-height: var(--target-min); color: var(--text-muted); font-size: var(--text-xs); }
  @media (forced-colors: active) {
    button[aria-current='page'] { border-color: Highlight; }
  }
  @media (max-width: 719px) {
    .nav { display: none; border-inline-end: 0; border-block-end: 1px solid var(--border); }
    .nav.open { display: block; max-height: 58vh; overflow: auto; }
    .brand { display: none; }
  }
</style>
