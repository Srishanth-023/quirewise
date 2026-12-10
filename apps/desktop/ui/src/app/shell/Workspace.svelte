<script lang="ts">
  import { t } from '../../lib/i18n';
  import DropZone from '../../lib/components/DropZone/DropZone.svelte';
  import Queue from '../../lib/features/queue/View.svelte';
  import RunBar from '../../lib/features/queue/RunBar.svelte';
  import Completion from '../../lib/features/queue/Completion.svelte';
  import Viewer from '../../lib/features/viewer/View.svelte';
  import Organizer from '../../lib/features/organize/View.svelte';
  import Editor from '../../lib/features/editor/EditorView.svelte';
  import { editorTools } from '../../lib/features/editor/model';
  import { files } from '../../lib/stores/files.svelte';
  import { jobs } from '../../lib/stores/jobs.svelte';
  import { tools, toolName } from '../../lib/stores/tools.svelte';
  import RightPanel from './RightPanel.svelte';

  interface Props {
    dragging: boolean;
    withoutFiles: boolean;
    onadd: () => void;
    oncancel: () => void;
    onanother: () => void;
  }

  let { dragging, withoutFiles, onadd, oncancel, onanother }: Props = $props();
  const tool = $derived(tools.selected);
  const hasFiles = $derived(files.entries.length > 0);
  const hasDetails = $derived(!!tool || (hasFiles && (!!files.selected?.report || files.suggestions.length > 0)));
  const showResults = $derived(!jobs.running && jobs.results.length > 0);
  const showRunBar = $derived(hasFiles || withoutFiles || jobs.running);
</script>

<div class="workspace">
  <section class="files" aria-label={t('workspace.title')}>
    {#if hasFiles}
      <Queue {onadd} />
    {:else if !jobs.running && !withoutFiles}
      <DropZone active={dragging} onchoose={onadd} />
    {/if}
  </section>

  <section class="stage" aria-label={t('workspace.preview')}>
    {#if showResults}
      <Completion {onanother} />
    {:else if hasFiles}
      {#if tool?.id === 'organize'}
        <Organizer {tool} />
      {:else if tool && editorTools.includes(tool.id)}
        <Editor {tool} />
      {:else}
        <Viewer />
      {/if}
    {/if}
  </section>

  <div class="options">
    <div class="options-body">
      <h1>{tool ? toolName(tool) : t('workspace.title')}</h1>
      {#if hasDetails}
        <RightPanel />
      {/if}
    </div>
    {#if showRunBar}
      <div class="run">
        <RunBar {oncancel} onfind={onanother} canRun={!files.adding && !!tool && (hasFiles || withoutFiles)} />
      </div>
    {/if}
  </div>
</div>

<style>
  .workspace {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    gap: var(--space-5);
    align-items: start;
  }
  h1 { margin: 0 0 var(--space-4); font-size: var(--text-xl); letter-spacing: -0.015em; }
  .files, .stage { min-width: 0; }
  /* Stacked: options come before the long page preview. */
  .stage { order: 3; }
  .options-body { display: grid; gap: var(--space-4); min-width: 0; }
  .options-body :global(.panel) { padding: 0; border: 0; background: transparent; }
  .run { padding-block-start: var(--space-4); }
  @media (min-width: 1060px) {
    .workspace {
      grid-template-columns: clamp(260px, 22vw, 320px) minmax(0, 1fr) clamp(320px, 27vw, 380px);
      gap: 0;
      height: 100%;
      align-items: stretch;
    }
    .stage { order: 0; }
    .files, .stage, .options { min-height: 0; overflow: auto; }
    .files { padding: var(--space-5); border-inline-end: 1px solid var(--border); background: var(--surface); }
    .stage { padding: var(--space-5); background: var(--surface-sunken); }
    .options {
      display: flex;
      flex-direction: column;
      overflow: hidden;
      border-inline-start: 1px solid var(--border);
      background: var(--surface);
    }
    .options-body { flex: 1; min-height: 0; overflow: auto; align-content: start; padding: var(--space-5); }
    .run { padding: var(--space-4) var(--space-5); border-block-start: 1px solid var(--border); }
  }
</style>
