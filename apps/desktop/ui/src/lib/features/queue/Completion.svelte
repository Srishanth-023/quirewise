<script lang="ts">
  import { t } from '../../i18n';
  import { ipc, toAppError } from '../../ipc/client';
  import Button from '../../components/Button/Button.svelte';
  import { files } from '../../stores/files.svelte';
  import { jobs } from '../../stores/jobs.svelte';
  import { toasts } from '../../stores/toasts.svelte';
  import { tools, nextToolsFor, toolName } from '../../stores/tools.svelte';
  import ResultsList from './ResultsList.svelte';
  import { effectivePath } from './results';

  interface Props {
    /** Opens the command palette so the user can pick another tool for the results. */
    onanother: () => void;
  }

  let { onanother }: Props = $props();

  async function run(action: (path: string) => Promise<void>, path: string): Promise<void> {
    try {
      await action(path);
    } catch (error) {
      toasts.error(toAppError(error));
    }
  }

  const nextSuggestions = $derived(nextToolsFor(tools.selected?.id, tools.items));

  /** Replaces the work list with the result files, ready for the next tool. */
  async function useResults(): Promise<void> {
    const paths = jobs.results.map(effectivePath);
    files.clear();
    await files.add(paths);
    onanother();
  }

  /** Replaces the work list with result files and selects a follow-up tool immediately. */
  async function useResultsWith(toolId: string): Promise<void> {
    const paths = jobs.results.map(effectivePath);
    files.clear();
    await files.add(paths);
    tools.select(toolId);
  }
</script>

{#if !jobs.running && jobs.results.length > 0}
  <div class="completion">
    <ResultsList
      results={jobs.results}
      downloading={jobs.downloading}
      ondownload={(paths) => void jobs.download(paths)}
      onopen={(path) => void run(ipc.openOutput, path)}
      onreveal={(path) => void run(ipc.revealOutput, path)}
    />
    <div class="follow-up">
      <Button variant="primary" onclick={() => void useResults()}>{t('result.another')}</Button>
      {#if nextSuggestions.length > 0}
        <div class="continue-row" aria-label="Continue with">
          <span class="continue-label">Continue with:</span>
          {#each nextSuggestions as tool (tool.id)}
            <button type="button" class="continue-chip" onclick={() => void useResultsWith(tool.id)}>
              {toolName(tool)}
            </button>
          {/each}
        </div>
      {/if}
    </div>
  </div>
{/if}

<style>
  .completion {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
  }
  .follow-up {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: var(--space-3);
  }
  .continue-row {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: var(--space-2);
  }
  .continue-label {
    font-size: var(--text-xs);
    color: var(--text-muted);
    font-weight: 600;
  }
  .continue-chip {
    min-height: 28px;
    padding: 3px var(--space-3);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-pill);
    background: var(--surface);
    color: var(--text);
    font-size: var(--text-xs);
  }
  .continue-chip:hover {
    border-color: var(--accent);
    background: var(--accent-surface);
    color: var(--accent);
  }
</style>
