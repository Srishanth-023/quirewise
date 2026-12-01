<script lang="ts">
  import { t } from '../../lib/i18n';
  import Icon from '../../lib/components/Icon.svelte';
  import { recipes } from '../../lib/features/recipes/recipes.svelte';
  import { hasPendingDownloads } from '../../lib/features/queue/results';
  import { files } from '../../lib/stores/files.svelte';
  import { jobs } from '../../lib/stores/jobs.svelte';

  interface Props {
    showCancel: boolean;
    oncancel: () => void;
  }

  let { showCancel, oncancel }: Props = $props();
  const recipeStatus = $derived.by(() => {
    if (jobs.running || files.adding) return null;
    if (recipes.running) return 'running';
    return (recipes.job ?? -1) > (jobs.current ?? -1) ? recipes.status : null;
  });

  const status = $derived.by(() => {
    if (jobs.cancelling) return 'cancelling';
    if (jobs.running) return jobs.current === null ? 'starting' : 'running';
    if (files.adding) return 'adding';
    if (recipeStatus) return recipeStatus;
    if (jobs.startFailed) return 'startFailed';
    return jobs.status ?? 'ready';
  });
  const message = $derived(recipeStatus ? t(`activity.recipe.${recipeStatus}`) : t(`activity.${status}`));
  const progress = $derived(files.entries.find((file) => file.progress)?.progress);
</script>

<footer class="statusbar" aria-label={t('activity.label')}>
  <div class="activity" role="status">
    <span class="marker" class:active={jobs.running || recipes.running || files.adding}
      class:success={status === 'completed'} class:error={status === 'completed-with-errors' || status === 'startFailed'}></span>
    <strong>{message}</strong>
    {#if jobs.running && progress && progress.total > 0}
      <span>{t('activity.progress', { done: progress.done, total: progress.total })}</span>
    {:else if !recipeStatus && jobs.results.length > 0 && (status === 'completed' || status === 'completed-with-errors' || status === 'cancelled')}
      <span>
        {t(hasPendingDownloads(jobs.results) ? 'activity.readyOutputs' : 'activity.outputs', {
          count: jobs.results.length,
        })}
      </span>
    {/if}
  </div>
  {#if showCancel && jobs.running && jobs.current !== null && !jobs.cancelling}
    <button type="button" onclick={oncancel}>{t('queue.cancel')}</button>
  {/if}
  <span class="count"><Icon name="file-pdf" />{t('files.count', { count: files.entries.length })}</span>
</footer>

<style>
  .statusbar {
    grid-area: status;
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    column-gap: var(--space-4);
    min-height: 38px;
    padding: var(--space-2) var(--workspace-gutter);
    border-block-start: 1px solid var(--border);
    background: var(--surface);
    color: var(--text-muted);
    font-size: var(--text-sm);
  }
  .activity, .count { display: flex; flex-wrap: wrap; align-items: center; gap: var(--space-3); }
  strong { color: var(--text); font-weight: 500; }
  .count { margin-inline-start: auto; }
  .marker { width: 8px; height: 8px; border-radius: 4px; background: var(--control-border); }
  .marker.active { background: var(--accent); }
  .marker.success { background: var(--success); }
  .marker.error { background: var(--danger); }
  button {
    min-height: var(--target-min);
    padding: 0 var(--space-3);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-control);
    background: var(--surface);
  }
  button:hover { background: var(--surface-2); }
</style>
