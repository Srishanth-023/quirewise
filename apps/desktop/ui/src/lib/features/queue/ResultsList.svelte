<script lang="ts">
  import Button from '../../components/Button/Button.svelte';
  import Icon from '../../components/Icon.svelte';
  import { formatBytes } from '../../format';
  import { t } from '../../i18n';
  import { baseName, effectivePath, pendingDownloadPaths, type TrackedOutput } from './results';

  interface Props {
    results: TrackedOutput[];
    downloading: boolean;
    customDir?: string | null;
    headingLevel?: 2 | 3;
    titleId?: string;
    ondownload: (paths: string[]) => void;
    onopen: (path: string) => void;
    onreveal: (path: string) => void;
  }

  let {
    results,
    downloading,
    customDir = null,
    headingLevel = 2,
    titleId = 'result-title',
    ondownload,
    onopen,
    onreveal,
  }: Props = $props();

  const pending = $derived(pendingDownloadPaths(results));
  const hasPending = $derived(pending.length > 0);
  const heading = $derived(hasPending ? t('result.readyTitle') : t('result.title'));
</script>

<section class="results-card" aria-labelledby={titleId}>
  <div class="header">
    <div class="title-group">
      {#if headingLevel === 2}
        <h2 id={titleId}>{heading}</h2>
      {:else}
        <h3 id={titleId}>{heading}</h3>
      {/if}
      {#if hasPending}
        <p class="help">{t('result.readyHelp')}</p>
      {/if}
    </div>
    {#if pending.length > 1}
      <Button variant="primary" disabled={downloading} onclick={() => ondownload(pending)}>
        <Icon name="download-simple" />
        {t('result.downloadAll', { count: pending.length })}
      </Button>
    {/if}
  </div>

  <ul>
    {#each results as result (result.path)}
      {@const target = effectivePath(result)}
      <li>
        <div class="info">
          <span class="name" title={target}>{baseName(target)}</span>
          <div class="meta">
            <span>{formatBytes(result.bytes)}</span>
            {#if result.pages !== null && result.pages !== undefined}
              <span>{t('result.pages', { count: result.pages })}</span>
            {/if}
            <span class="badge" class:saved={Boolean(result.savedPath)} class:ready={!result.savedPath}>
              {#if !result.savedPath}
                {t('result.readyBadge')}
              {:else if customDir}
                {t('result.savedBadgeCustom')}
              {:else}
                {t('result.savedBadge')}
              {/if}
            </span>
          </div>
        </div>
        <div class="actions">
          {#if !result.savedPath}
            <Button
              variant={pending.length === 1 ? 'primary' : 'secondary'}
              disabled={downloading}
              onclick={() => ondownload([result.path])}
            >
              <Icon name="download-simple" />
              {t('result.download')}
            </Button>
          {/if}
          <Button onclick={() => onopen(target)}>{t('result.open')}</Button>
          {#if result.savedPath}
            <Button onclick={() => onreveal(target)}>
              <Icon name="folder-open" />
              {t('result.reveal')}
            </Button>
          {/if}
        </div>
      </li>
    {/each}
  </ul>
</section>

<style>
  .results-card {
    padding: var(--space-4);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  .header {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;
    gap: var(--space-3);
    flex-wrap: wrap;
    margin-block-end: var(--space-3);
  }
  .title-group h2,
  .title-group h3 {
    margin: 0;
  }
  .help {
    margin: var(--space-1) 0 0;
    color: var(--text-muted);
    font-size: var(--text-sm);
  }
  ul {
    list-style: none;
    margin: 0;
    padding: 0;
  }
  li {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    padding-block: var(--space-2);
    border-top: 1px solid var(--border);
    flex-wrap: wrap;
  }
  li:first-child {
    border-top: 0;
    padding-block-start: 0;
  }
  .info {
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
    min-width: 0;
    flex: 1 1 220px;
  }
  .name {
    font-weight: 500;
    overflow-wrap: anywhere;
  }
  .meta {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    flex-wrap: wrap;
    color: var(--text-muted);
    font-size: var(--text-xs);
  }
  .badge {
    display: inline-flex;
    align-items: center;
    padding: 0 var(--space-2);
    min-height: 20px;
    border-radius: var(--radius-control);
    font-weight: 500;
  }
  .badge.ready {
    background: var(--accent-surface);
    color: var(--accent);
    border: 1px solid var(--accent);
  }
  .badge.saved {
    background: var(--surface);
    color: var(--success);
    border: 1px solid var(--success);
  }
  .actions {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    flex-wrap: wrap;
  }
</style>
