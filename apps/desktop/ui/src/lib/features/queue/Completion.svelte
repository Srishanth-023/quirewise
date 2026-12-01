<script lang="ts">
  import { t } from '../../i18n';
  import { ipc, toAppError } from '../../ipc/client';
  import Button from '../../components/Button/Button.svelte';
  import { files } from '../../stores/files.svelte';
  import { jobs } from '../../stores/jobs.svelte';
  import { toasts } from '../../stores/toasts.svelte';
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

  /** Replaces the work list with the result files, ready for the next tool. */
  async function useResults(): Promise<void> {
    const paths = jobs.results.map(effectivePath);
    files.clear();
    await files.add(paths);
    onanother();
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
    align-items: center;
  }
</style>
