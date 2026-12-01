<script lang="ts">
  import { onMount } from 'svelte';
  import { t } from '../../i18n';
  import { ipc, toAppError, type RecentFile } from '../../ipc/client';
  import Button from '../../components/Button/Button.svelte';
  import Icon from '../../components/Icon.svelte';
  import Thumbnail from '../../components/Thumbnail/Thumbnail.svelte';
  import { files } from '../../stores/files.svelte';
  import { toasts } from '../../stores/toasts.svelte';

  let recent = $state<RecentFile[]>([]);
  let loading = $state(true);
  let unavailable = $state(false);

  export async function refresh(): Promise<void> {
    loading = true;
    unavailable = false;
    try {
      recent = await ipc.recentList();
    } catch {
      unavailable = true;
    } finally {
      loading = false;
    }
  }

  async function clear(): Promise<void> {
    try {
      await ipc.recentClear();
      recent = [];
    } catch (error) {
      toasts.error(toAppError(error));
    }
  }

  onMount(() => void refresh());
</script>

<section aria-labelledby="recent-title">
  <div class="head">
    <h2 id="recent-title"><Icon name="clock-counter-clockwise" size={20} /> {t('recent.title')}</h2>
    {#if recent.length > 0}
      <Button onclick={() => void clear()}>{t('recent.clear')}</Button>
    {/if}
  </div>

  {#if loading}
    <p class="empty" role="status">{t('recent.loading')}</p>
  {:else if unavailable}
    <p class="empty" role="status">{t('recent.unavailable')}</p>
    <Button onclick={() => void refresh()}>{t('recent.retry')}</Button>
  {:else if recent.length === 0}
    <div class="empty-state">
      <strong>{t('recent.emptyTitle')}</strong>
      <p class="empty">{t('recent.empty')}</p>
    </div>
  {:else}
    <ul class="recent-list">
      {#each recent as file (file.path)}
        <li>
          <button type="button" aria-label={t('recent.open', { name: file.name })} onclick={() => void files.add([file.path])}>
            <span class="snapshot"><Thumbnail path={file.path} page={0} edge={72} caption={false} /></span>
            <span class="name">{file.name}</span>
            <Icon name="arrow-right" />
          </button>
        </li>
      {/each}
    </ul>
  {/if}
</section>

<style>
  section {
    padding: var(--space-5);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  .head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: var(--space-3);
    flex-wrap: wrap;
    margin-bottom: var(--space-4);
  }
  h2 {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    margin: 0;
  }
  .empty-state {
    padding: var(--space-5);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--bg);
  }
  strong { font-weight: 600; }
  .empty {
    margin: var(--space-2) 0 0;
    color: var(--text-muted);
  }
  .recent-list {
    list-style: none;
    margin: 0;
    padding: 0;
  }
  li + li { border-block-start: 1px solid var(--border); }
  button {
    width: 100%;
    padding: var(--space-3);
    border: 1px solid transparent;
    border-radius: var(--radius-panel);
    background: transparent;
    display: flex;
    align-items: center;
    gap: var(--space-4);
    text-align: start;
  }
  button:hover {
    background: var(--surface-2);
    border-color: var(--border);
  }
  .name {
    flex: 1;
    min-width: 0;
    max-width: 100%;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .snapshot { flex: none; width: 32px; }
  .snapshot :global(img) { height: 40px; object-fit: contain; }
  .snapshot :global(.blank) { height: 40px; font-size: 0; }
</style>
