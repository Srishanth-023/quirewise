<script lang="ts">
  import type { ComponentProps } from 'svelte';
  import Button from '../Button/Button.svelte';
  import Icon from '../Icon.svelte';

  interface Props {
    title: string;
    description: string;
    icon?: ComponentProps<typeof Icon>['name'];
    primaryLabel?: string;
    onprimary?: () => void;
    secondaryLabel?: string;
    onsecondary?: () => void;
  }

  let { title, description, icon = 'file-pdf', primaryLabel, onprimary, secondaryLabel, onsecondary }: Props = $props();
</script>

<section class="empty-state" aria-label={title}>
  <span class="glyph" aria-hidden="true"><Icon name={icon} size={20} /></span>
  <h2>{title}</h2>
  <p>{description}</p>
  {#if primaryLabel || secondaryLabel}
    <div class="actions">
      {#if primaryLabel && onprimary}
        <Button variant="primary" onclick={onprimary}>{primaryLabel}</Button>
      {/if}
      {#if secondaryLabel && onsecondary}
        <Button onclick={onsecondary}>{secondaryLabel}</Button>
      {/if}
    </div>
  {/if}
</section>

<style>
  .empty-state {
    display: grid;
    justify-items: center;
    text-align: center;
    gap: var(--space-3);
    padding: var(--space-7) var(--space-6);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  .glyph {
    display: grid;
    place-items: center;
    width: 44px;
    height: 44px;
    border-radius: var(--radius-panel);
    background: var(--surface-2);
    color: var(--text-muted);
  }
  h2 { margin: 0; font-size: var(--text-md); font-weight: 600; color: var(--text); }
  p { margin: 0; max-width: 46ch; color: var(--text-muted); font-size: var(--text-sm); }
  .actions { display: flex; flex-wrap: wrap; justify-content: center; gap: var(--space-3); margin-top: var(--space-2); }
</style>
