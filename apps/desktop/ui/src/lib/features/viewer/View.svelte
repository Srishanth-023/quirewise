<script lang="ts">
  import { t } from '../../i18n';
  import PageGrid from '../../components/PageGrid/PageGrid.svelte';
  import PasswordPrompt from '../password/PasswordPrompt.svelte';
  import { files } from '../../stores/files.svelte';

  const entry = $derived(files.selected);
  const locked = $derived(
    entry?.problem?.code === 'QW-PDF-ENCRYPTED' ||
      entry?.problem?.code === 'QW-PDF-WRONG-PASSWORD' ||
      entry?.report?.locked === true,
  );

  let zoom = $state(100);
  let activePage = $state(1);

  $effect(() => {
    void entry?.id;
    activePage = 1;
    zoom = 100;
  });

  function stepPage(delta: number): void {
    const max = entry?.report?.page_count ?? 1;
    activePage = Math.max(1, Math.min(max, activePage + delta));
  }
</script>

<section aria-labelledby={entry ? 'viewer-title' : undefined}>
  {#if !entry}
    <p class="empty">{t('viewer.empty')}</p>
  {:else}
    <div class="viewer-bar">
      <h2 id="viewer-title">
        {entry.name}
        {#if entry.report && !entry.report.locked}
          <span class="mono count">{t('viewer.pages', { count: entry.report.page_count })}</span>
        {/if}
      </h2>
      {#if entry.kind === 'pdf' && entry.report && !locked}
        <div class="controls" aria-label="Viewer controls">
          <button type="button" onclick={() => stepPage(-1)} disabled={activePage <= 1} aria-label="Previous page">Prev</button>
          <span class="mono page-indicator">{activePage}/{entry.report.page_count}</span>
          <button type="button" onclick={() => stepPage(1)} disabled={activePage >= entry.report.page_count} aria-label="Next page">Next</button>
          <button type="button" onclick={() => (zoom = Math.max(75, zoom - 25))} disabled={zoom <= 75} aria-label="Zoom out">-</button>
          <button type="button" onclick={() => (zoom = 100)} aria-label="Reset zoom">{zoom}%</button>
          <button type="button" onclick={() => (zoom = Math.min(150, zoom + 25))} disabled={zoom >= 150} aria-label="Zoom in">+</button>
        </div>
      {/if}
    </div>
    {#if entry.kind !== 'pdf'}
      <p class="empty">{entry.kind === 'image' ? t('viewer.imageFile') : t('viewer.otherFile')}</p>
    {:else if locked}
      <PasswordPrompt {entry} />
    {:else if entry.problem}
      <p class="error">{entry.problem.message} <span class="mono">({entry.problem.code})</span></p>
    {:else if entry.report}
      <div class="zoom-frame" style={`--viewer-zoom: ${zoom / 100};`}>
        {#key `${entry.id}:${files.passwordFor(entry.id) !== null}`}
          <PageGrid path={entry.path} password={files.passwordFor(entry.id)} pageCount={entry.report.page_count} />
        {/key}
      </div>
    {:else}
      <p class="empty" role="status">{t('viewer.loading')}</p>
    {/if}
  {/if}
</section>

<style>
  .viewer-bar {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    margin: 0 0 var(--space-4);
  }
  h2 {
    margin: 0;
    overflow-wrap: anywhere;
  }
  .controls {
    display: flex;
    align-items: center;
    gap: var(--space-2);
  }
  .controls button {
    min-height: 30px;
    padding: 0 var(--space-2);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-control);
    background: var(--surface);
    font-size: var(--text-xs);
  }
  .controls button:hover:not(:disabled) {
    background: var(--surface-2);
  }
  .controls button:disabled {
    opacity: 0.45;
  }
  .page-indicator {
    font-size: var(--text-xs);
    color: var(--text-secondary);
    padding: 0 var(--space-1);
  }
  .zoom-frame {
    transform-origin: top left;
    zoom: var(--viewer-zoom, 1);
  }
  .count {
    color: var(--text-muted);
    font-weight: 400;
  }
  .empty {
    color: var(--text-muted);
  }
  .error {
    color: var(--danger);
  }
</style>
