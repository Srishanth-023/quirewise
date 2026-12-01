<script lang="ts">
  import { t, tDynamic } from '../../lib/i18n';
  import Inspect from '../../lib/features/inspect/View.svelte';
  import Icon from '../../lib/components/Icon.svelte';
  import RegionPicker from '../../lib/features/split-by-text/RegionPicker.svelte';
  import SmartSplitPlan from '../../lib/features/ai/SmartSplitPlan.svelte';
  import SchemaForm from '../../lib/forms/SchemaForm.svelte';
  import { formFor, ruleMet } from '../../lib/forms/toolForms';
  import { toolOptions } from '../../lib/stores/options.svelte';
  import { files } from '../../lib/stores/files.svelte';
  import { tools } from '../../lib/stores/tools.svelte';
  import type { Suggestion } from '../../lib/ipc/generated';

  // Which registered tool answers each suggestion. A chip shows only when that tool exists, so
  // the panel never offers something this build cannot run.
  const suggestionTool: Record<Suggestion, string> = {
    unlock: 'unlock',
    ocr: 'ocr',
    merge: 'merge',
    'images-to-pdf': 'images-to-pdf',
    'word-to-pdf': 'word-to-pdf',
    'power-point-to-pdf': 'powerpoint-to-pdf',
    'excel-to-pdf': 'excel-to-pdf',
    'html-to-pdf': 'html-to-pdf',
  };

  const offered = $derived(
    files.suggestions.filter((s) => tools.items.some((tool) => tool.id === suggestionTool[s])),
  );
  const report = $derived(files.selected?.report);
  /** The region picker shows for tools that ask for one, when their own rule is met. */
  const picking = $derived.by(() => {
    const tool = tools.selected;
    if (!tool) return false;
    const hint = formFor(tool.id).regionPicker;
    return !!hint && ruleMet(hint.when, toolOptions.values(tool));
  });
</script>

<aside id="workspace-details" class="panel" aria-label={t('workspace.details')} tabindex="-1">
  {#if !tools.selected && offered.length > 0}
    <section aria-labelledby="suggest-title">
      <h2 id="suggest-title">{t('suggest.title')}</h2>
      <div class="chips">
        {#each offered as suggestion (suggestion)}
          <button type="button" onclick={() => tools.select(suggestionTool[suggestion])}>
            {tDynamic(`suggest.${suggestion}`)}
          </button>
        {/each}
      </div>
    </section>
  {/if}

  {#if tools.selected}
    <section aria-labelledby="options-title">
      <h2 id="options-title"><Icon name="sliders-horizontal" size={20} /> {t('options.title')}</h2>
      {#key tools.selected.id}
        <SchemaForm tool={tools.selected} />
        {#if picking}
          <RegionPicker tool={tools.selected} />
        {/if}
        {#if formFor(tools.selected.id).smartSplit}
          <SmartSplitPlan tool={tools.selected} />
        {/if}
      {/key}
    </section>
  {/if}

  {#if report}
    <Inspect {report} />
  {/if}
</aside>

<style>
  .panel {
    display: flex;
    flex-direction: column;
    gap: var(--space-5);
    min-width: 0;
    padding: var(--space-5);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
    scroll-margin-block-start: var(--space-5);
  }
  h2 {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    margin: 0 0 var(--space-3);
  }
  .panel > :global(section + section) {
    border-block-start: 1px solid var(--border);
    padding-block-start: var(--space-5);
  }
  .chips {
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-3);
  }
  .chips button {
    min-height: 32px;
    padding: 0 var(--space-4);
    border: 1px solid var(--accent);
    border-radius: var(--radius-control);
    background: transparent;
    color: var(--accent);
    font-weight: 500;
  }
  .chips button:hover { background: var(--accent-surface); }
</style>
