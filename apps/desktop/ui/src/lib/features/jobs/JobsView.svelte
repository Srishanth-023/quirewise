<script lang="ts">
  import { t } from '../../i18n';
  import { ipc, toAppError } from '../../ipc/client';
  import Button from '../../components/Button/Button.svelte';
  import EmptyState from '../../components/EmptyState/EmptyState.svelte';
  import ResultsList from '../queue/ResultsList.svelte';
  import { files } from '../../stores/files.svelte';
  import { jobs } from '../../stores/jobs.svelte';
  import { toasts } from '../../stores/toasts.svelte';
  import { tools, toolName } from '../../stores/tools.svelte';

  interface Props {
    onbrowse: () => void;
    onworkspace: () => void;
    oncancel: () => void;
  }

  let { onbrowse, onworkspace, oncancel }: Props = $props();

  async function runAction(fn: (p: string) => Promise<void>, path: string): Promise<void> {
    try {
      await fn(path);
    } catch (error) {
      toasts.error(toAppError(error));
    }
  }

  const activeTool = $derived(tools.selected);
  const activeState = $derived.by(() => {
    if (jobs.cancelling) return 'cancelling';
    if (jobs.running) return jobs.current === null ? 'preparing' : 'processing';
    if (jobs.startFailed) return 'failed';
    if (jobs.status === 'completed' || jobs.status === 'completed-with-errors') return 'ready';
    if (jobs.status === 'cancelled') return 'cancelled';
    return 'idle';
  });
</script>

<div class="jobs-view">
  <header class="head">
    <div>
      <h1>Jobs & Results</h1>
      <p class="subtitle">Track active document processing, staged outputs, and batch retries.</p>
    </div>
    <div class="head-actions">
      {#if jobs.running}
        <Button onclick={oncancel} disabled={jobs.current === null || jobs.cancelling}>
          {t(jobs.cancelling ? 'activity.cancelling' : 'queue.cancel')}
        </Button>
      {:else if jobs.hasFailures}
        <Button variant="primary" onclick={() => void jobs.retryFailed()}>{t('queue.retry')}</Button>
      {/if}
      <Button onclick={onworkspace}>Return to Workspace</Button>
    </div>
  </header>

  {#if activeState === 'idle' && jobs.results.length === 0 && files.entries.length === 0}
    <EmptyState
      title="No active or completed jobs"
      description="Processing jobs will appear here with truthful stage progress, outputs, and retry controls."
      icon="play"
      primaryLabel="Browse Tools"
      onprimary={onbrowse}
      secondaryLabel="Open Workspace"
      onsecondary={onworkspace}
    />
  {:else}
    <section class="status-panel" aria-live="polite">
      <div class="row">
        <strong>Current State</strong>
        <span class="badge mono">{activeState}</span>
      </div>
      {#if activeTool}
        <div class="row">
          <span>Selected tool</span>
          <span>{toolName(activeTool)}</span>
        </div>
      {/if}
      <div class="row">
        <span>Input files</span>
        <span>{files.entries.length}</span>
      </div>
      <div class="row">
        <span>Staged / Saved outputs</span>
        <span>{jobs.results.length}</span>
      </div>
    </section>

    {#if jobs.results.length > 0}
      <section class="results-section">
        <ResultsList
          results={jobs.results}
          downloading={jobs.downloading}
          ondownload={(paths) => void jobs.download(paths)}
          onopen={(path) => void runAction(ipc.openOutput, path)}
          onreveal={(path) => void runAction(ipc.revealOutput, path)}
        />
      </section>
    {/if}
  {/if}
</div>

<style>
  .jobs-view { display: grid; gap: var(--space-5); }
  .head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-end; gap: var(--space-4); }
  .subtitle { margin: var(--space-2) 0 0; color: var(--text-muted); font-size: var(--text-sm); }
  .head-actions { display: flex; flex-wrap: wrap; gap: var(--space-3); }
  .status-panel {
    display: grid;
    gap: var(--space-2);
    padding: var(--space-4) var(--space-5);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  .row { display: flex; justify-content: space-between; align-items: center; gap: var(--space-4); font-size: var(--text-sm); }
  .badge {
    padding: 2px var(--space-2);
    border: 1px solid var(--border-strong);
    border-radius: var(--radius-control);
    background: var(--surface-2);
    font-size: var(--text-xs);
  }
  .results-section { display: grid; gap: var(--space-3); }
</style>
