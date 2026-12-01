<script lang="ts">
  import { t } from '../../i18n';
  import Button from '../../components/Button/Button.svelte';
  import Icon from '../../components/Icon.svelte';
  import { files } from '../../stores/files.svelte';
  import { jobs } from '../../stores/jobs.svelte';
  import { tools, toolName } from '../../stores/tools.svelte';

  interface Props {
    oncancel: () => void;
    onfind: () => void;
    canRun: boolean;
  }

  let { oncancel, onfind, canRun }: Props = $props();
  const tool = $derived(tools.selected);
</script>

<div class="bar">
  {#if jobs.running}
    <Button onclick={oncancel} disabled={jobs.current === null || jobs.cancelling}>
      <Icon name="stop" /> {t(jobs.cancelling ? 'activity.cancelling' : 'queue.cancel')}
    </Button>
  {:else}
    {#if tool}
      <Button variant="primary" disabled={!canRun} onclick={() => void jobs.run(tool)}>
        <Icon name="play" />
        {files.entries.length === 0
          ? t('queue.runAddress', { tool: toolName(tool) })
          : t('queue.run', { tool: toolName(tool), count: files.entries.length })}
      </Button>
    {:else}
      <Button variant="primary" onclick={onfind}><Icon name="magnifying-glass" /> {t('queue.findTool')}</Button>
      <span class="hint">{t('queue.noTool')}</span>
    {/if}
    {#if jobs.hasFailures}
      <Button onclick={() => void jobs.retryFailed()} disabled={files.adding}><Icon name="arrow-clockwise" /> {t('queue.retry')}</Button>
    {/if}
  {/if}
</div>

<style>
  .bar {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    flex-wrap: wrap;
  }
  .hint { color: var(--text-muted); }
</style>
