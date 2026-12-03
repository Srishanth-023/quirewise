<script lang="ts">
  import Button from '../Button/Button.svelte';
  import Icon from '../Icon.svelte';

  interface Props {
    title: string;
    message: string;
    details?: string;
    fileSafetyNote?: string;
    primaryLabel?: string;
    onprimary?: () => void;
    secondaryLabel?: string;
    onsecondary?: () => void;
  }

  let {
    title,
    message,
    details,
    fileSafetyNote = 'Your original files were not modified.',
    primaryLabel,
    onprimary,
    secondaryLabel,
    onsecondary,
  }: Props = $props();
</script>

<section class="error-state" role="alert">
  <div class="head">
    <span class="glyph" aria-hidden="true"><Icon name="warning" size={20} /></span>
    <div>
      <h3>{title}</h3>
      <p>{message}</p>
      {#if fileSafetyNote}
        <p class="safety">{fileSafetyNote}</p>
      {/if}
    </div>
  </div>

  {#if details}
    <details class="diagnostics">
      <summary>Diagnostic details</summary>
      <pre class="mono">{details}</pre>
    </details>
  {/if}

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
  .error-state {
    display: grid;
    gap: var(--space-3);
    padding: var(--space-4) var(--space-5);
    border: 1px solid var(--danger);
    border-radius: var(--radius-panel);
    background: var(--accent-surface);
  }
  .head { display: flex; align-items: flex-start; gap: var(--space-3); }
  .glyph { color: var(--danger); flex: none; margin-top: 2px; }
  h3 { margin: 0 0 var(--space-1); font-size: var(--text-base); font-weight: 600; color: var(--text); }
  p { margin: 0; font-size: var(--text-sm); color: var(--text-secondary); }
  .safety { margin-top: var(--space-1); color: var(--text-muted); font-size: var(--text-xs); }
  .diagnostics summary { cursor: pointer; font-size: var(--text-xs); color: var(--text-muted); }
  .diagnostics pre {
    margin: var(--space-2) 0 0;
    padding: var(--space-3);
    border: 1px solid var(--border);
    border-radius: var(--radius-control);
    background: var(--surface);
    font-size: var(--text-xs);
    overflow: auto;
  }
  .actions { display: flex; flex-wrap: wrap; gap: var(--space-3); }
</style>
