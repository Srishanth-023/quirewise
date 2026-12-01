<script lang="ts">
  import { t } from '../../i18n';
  import Button from '../../components/Button/Button.svelte';
  import Icon from '../../components/Icon.svelte';
  import { files } from '../../stores/files.svelte';
  import { jobs } from '../../stores/jobs.svelte';
  import { settings } from '../../stores/settings.svelte';
  import { tools, toolName } from '../../stores/tools.svelte';

  interface Props {
    oncancel: () => void;
    onfind: () => void;
    canRun: boolean;
  }

  let { oncancel, onfind, canRun }: Props = $props();
  const tool = $derived(tools.selected);

  function onAutoDownload(event: Event): void {
    void settings.update({ auto_download: (event.currentTarget as HTMLInputElement).checked });
  }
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
      {#if settings.value}
        <label class="auto-download">
          <input
            type="checkbox"
            checked={settings.value.auto_download ?? false}
            onchange={onAutoDownload}
          />
          {t('queue.autoDownload')}
        </label>
      {/if}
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
  .auto-download {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    min-height: var(--target-min);
    color: var(--text-muted);
    font-size: var(--text-sm);
  }
  .hint { color: var(--text-muted); }
</style>
