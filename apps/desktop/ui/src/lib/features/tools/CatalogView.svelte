<script lang="ts">
  import { t, tDynamic } from '../../i18n';
  import Icon from '../../components/Icon.svelte';
  import EmptyState from '../../components/EmptyState/EmptyState.svelte';
  import { tools, toolCategory, toolName, type Category } from '../../stores/tools.svelte';

  interface Props {
    ontool: (id: string) => void;
  }

  let { ontool }: Props = $props();
  let query = $state('');
  let selectedCategory = $state<Category | 'all'>('all');

  const filtered = $derived.by(() => {
    const byQuery = tools.search(query);
    return selectedCategory === 'all'
      ? byQuery
      : byQuery.filter((tool) => toolCategory(tool) === selectedCategory);
  });

  const groups = $derived(tools.grouped(tools.items));
  const groupedFiltered = $derived(tools.grouped(filtered));
  const favorites = $derived(tools.favoriteTools);
  const recents = $derived(tools.recentTools);

  function descriptionFor(id: string, group: string): string {
    return tDynamic(`home.tool.${id}`, tDynamic(`tools.group.${group}`, 'Local PDF tool'));
  }
</script>

<div class="catalog">
  <header class="head">
    <div>
      <h1>Tools Catalog</h1>
      <p class="subtitle">All PDF operations run locally on this device from ToolRegistry ({tools.items.length} capabilities).</p>
    </div>
    <label class="search">
      <Icon name="magnifying-glass" />
      <input
        type="search"
        bind:value={query}
        placeholder="Search tools or tasks (e.g. combine, shrink, redact, OCR)..."
        aria-label="Search tools catalog"
      />
    </label>
  </header>

  <div class="chips" role="tablist" aria-label="Filter by category">
    <button
      type="button"
      role="tab"
      aria-selected={selectedCategory === 'all'}
      class:active={selectedCategory === 'all'}
      onclick={() => (selectedCategory = 'all')}
    >
      All ({tools.items.length})
    </button>
    {#each groups as { group, tools: gTools } (group)}
      <button
        type="button"
        role="tab"
        aria-selected={selectedCategory === group}
        class:active={selectedCategory === group}
        onclick={() => (selectedCategory = group)}
      >
        {t(`tools.group.${group}`)} ({gTools.length})
      </button>
    {/each}
  </div>

  {#if !query.trim() && selectedCategory === 'all' && (favorites.length > 0 || recents.length > 0)}
    <div class="highlights">
      {#if favorites.length > 0}
        <section aria-label="Pinned tools" class="strip">
          <h2>Pinned Tools</h2>
          <div class="grid">
            {#each favorites as tool (tool.id)}
              <div class="card">
                <button type="button" class="card-main" onclick={() => ontool(tool.id)}>
                  <strong>{toolName(tool)}</strong>
                  <span>{descriptionFor(tool.id, toolCategory(tool))}</span>
                </button>
                <button
                  type="button"
                  class="pin pinned"
                  aria-label={`Unpin ${toolName(tool)}`}
                  onclick={() => tools.toggleFavorite(tool.id)}
                >
                  ★
                </button>
              </div>
            {/each}
          </div>
        </section>
      {/if}
      {#if recents.length > 0}
        <section aria-label="Recent tools" class="strip">
          <h2>Recent Tools</h2>
          <div class="recent-row">
            {#each recents.slice(0, 5) as tool (tool.id)}
              <button type="button" class="recent-pill" onclick={() => ontool(tool.id)}>
                {toolName(tool)}
              </button>
            {/each}
          </div>
        </section>
      {/if}
    </div>
  {/if}

  {#if !tools.loaded}
    <p role="status" class="status">{t('tools.loading')}</p>
  {:else if groupedFiltered.length === 0}
    <EmptyState
      title="No matching tools"
      description={`No tools matched "${query.trim() || selectedCategory}". Try another task keyword such as merge, compress, OCR, or redact.`}
      icon="magnifying-glass"
      primaryLabel="Clear filters"
      onprimary={() => {
        query = '';
        selectedCategory = 'all';
      }}
    />
  {:else}
    <div class="sections">
      {#each groupedFiltered as { group, tools: gTools } (group)}
        <section class="group-section">
          <h2>{t(`tools.group.${group}`)}</h2>
          <div class="grid">
            {#each gTools as tool (tool.id)}
              {@const pinned = tools.isFavorite(tool.id)}
              <div class="card">
                <button type="button" class="card-main" onclick={() => ontool(tool.id)}>
                  <div class="card-top">
                    <strong>{toolName(tool)}</strong>
                    <span class="meta mono">{tool.input_mode === 'all-together' ? 'Multi-file' : 'Per-file'}</span>
                  </div>
                  <span>{descriptionFor(tool.id, group)}</span>
                </button>
                <button
                  type="button"
                  class="pin"
                  class:pinned
                  aria-label={pinned ? `Unpin ${toolName(tool)}` : `Pin ${toolName(tool)}`}
                  onclick={() => tools.toggleFavorite(tool.id)}
                >
                  {pinned ? '★' : '☆'}
                </button>
              </div>
            {/each}
          </div>
        </section>
      {/each}
    </div>
  {/if}
</div>

<style>
  .catalog { display: grid; gap: var(--space-5); }
  .head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-end; gap: var(--space-4); }
  .subtitle { margin: var(--space-2) 0 0; color: var(--text-muted); font-size: var(--text-sm); }
  .search {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    min-width: min(360px, 100%);
    padding: 0 var(--space-3);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-control);
    background: var(--surface);
  }
  .search input { flex: 1; min-height: 36px; border: 0; background: transparent; color: var(--text); }
  .search input:focus-visible { outline: none; }
  .search:focus-within { outline: var(--focus-ring-width) solid var(--focus); outline-offset: var(--focus-ring-offset); }
  .chips { display: flex; flex-wrap: wrap; gap: var(--space-2); }
  .chips button {
    min-height: 30px;
    padding: 0 var(--space-3);
    border: 1px solid var(--border);
    border-radius: var(--radius-control);
    background: var(--surface);
    color: var(--text-secondary);
    font-size: var(--text-xs);
  }
  .chips button.active {
    border-color: var(--accent);
    background: var(--accent-surface);
    color: var(--accent);
    font-weight: 600;
  }
  .highlights { display: grid; gap: var(--space-4); padding: var(--space-4); border: 1px solid var(--border); border-radius: var(--radius-panel); background: var(--surface); }
  .strip h2, .group-section h2 { margin: 0 0 var(--space-3); font-size: var(--text-sm); font-weight: 600; color: var(--text-secondary); }
  .recent-row { display: flex; flex-wrap: wrap; gap: var(--space-2); }
  .recent-pill {
    min-height: 30px;
    padding: 0 var(--space-3);
    border: 1px solid var(--border-strong);
    border-radius: var(--radius-control);
    background: var(--surface-2);
    font-size: var(--text-xs);
  }
  .recent-pill:hover { border-color: var(--accent); color: var(--accent); }
  .sections { display: grid; gap: var(--space-6); }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: var(--space-3); }
  .card {
    display: flex;
    align-items: stretch;
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  .card:hover { border-color: var(--border-strong); }
  .card-main {
    flex: 1;
    min-width: 0;
    display: grid;
    gap: var(--space-1);
    padding: var(--space-3) var(--space-4);
    border: 0;
    background: transparent;
    text-align: start;
  }
  .card-main:hover { background: var(--accent-surface); }
  .card-top { display: flex; justify-content: space-between; align-items: baseline; gap: var(--space-2); }
  .card-main strong { font-size: var(--text-base); color: var(--text); font-weight: 600; }
  .card-main span { font-size: var(--text-xs); color: var(--text-muted); }
  .meta { font-size: var(--text-xs); color: var(--text-muted); }
  .pin {
    width: 34px;
    border: 0;
    border-inline-start: 1px solid var(--border);
    background: transparent;
    color: var(--text-muted);
  }
  .pin.pinned { color: var(--accent); }
  .status { color: var(--text-muted); }
</style>
