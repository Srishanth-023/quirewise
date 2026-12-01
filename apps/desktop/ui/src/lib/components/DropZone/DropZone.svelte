<script lang="ts">
  import { t } from '../../i18n';
  import Button from '../Button/Button.svelte';
  import Icon from '../Icon.svelte';

  interface Props {
    /** True while files are dragged over the window. */
    active?: boolean;
    onchoose: () => void;
  }

  let { active = false, onchoose }: Props = $props();
</script>

<section class="zone" class:active aria-labelledby="drop-title">
  <span class="upload-icon"><Icon name="file-arrow-up" size={20} /></span>
  <div>
    <h2 id="drop-title">{t('drop.title')}</h2>
    <p>{t('drop.hint')}</p>
  </div>
  <div class="actions">
    <Button variant="primary" onclick={onchoose}><Icon name="folder-open" /> {t('drop.browse')}</Button>
    <kbd>Ctrl+O</kbd>
  </div>
</section>

<style>
  .zone {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: var(--space-4);
    padding: var(--space-7) var(--space-5);
    border: 1px dashed var(--control-border);
    border-radius: var(--radius-panel);
    background: var(--accent-surface);
    text-align: center;
    transition: background-color var(--motion-fast) var(--ease);
  }
  .active {
    border-style: solid;
    border-color: var(--accent);
    background: var(--selection);
  }
  .upload-icon {
    display: grid;
    place-items: center;
    width: 48px;
    height: 48px;
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
    color: var(--accent);
  }
  h2,
  p {
    margin: 0;
  }
  p {
    margin-block-start: var(--space-2);
    color: var(--text-muted);
  }
  .actions { display: flex; align-items: center; gap: var(--space-4); }
  kbd { color: var(--text-muted); font-size: var(--text-xs); }
</style>
