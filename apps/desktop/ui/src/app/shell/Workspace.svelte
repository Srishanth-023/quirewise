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
</script>

<div class="workspace" class:with-details={hasDetails}>
  <header class="heading">
    <h1>{tool ? toolName(tool) : t('workspace.title')}</h1>
    {#if hasDetails}
      <a href="#workspace-details">{t(tool ? 'options.title' : 'workspace.details')}</a>
    {/if}
  </header>

  <div class="inputs">
    {#if hasFiles || withoutFiles || jobs.running}
      <RunBar {oncancel} onfind={onanother} canRun={!files.adding && !!tool && (hasFiles || withoutFiles)} />
    {/if}
    <Completion {onanother} />
    {#if hasFiles}
      <Queue {onadd} />
    {:else if !jobs.running && !withoutFiles}
      <DropZone active={dragging} onchoose={onadd} />
    {/if}
  </div>

  {#if hasDetails}
    <RightPanel />
  {/if}

  {#if hasFiles}
    <div class="preview">
      {#if tool?.id === 'organize'}
        <Organizer {tool} />
      {:else if tool && editorTools.includes(tool.id)}
        <Editor {tool} />
      {:else}
        <Viewer />
      {/if}
    </div>
  {/if}
</div>

<style>
  .workspace {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    align-items: start;
    gap: var(--space-5);
  }
  .heading { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: baseline; gap: var(--space-3); }
  h1 { margin: 0; font-size: var(--text-display); letter-spacing: -0.025em; }
  a { display: inline-flex; align-items: center; min-height: var(--target-min); color: var(--accent); }
  .inputs { display: grid; gap: var(--space-5); min-width: 0; }
  .preview {
    min-width: 0;
    padding: var(--space-5);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  @media (min-width: 1060px) {
    .with-details { grid-template-columns: minmax(0, 1fr) minmax(260px, 310px); grid-template-rows: auto auto 1fr; }
    .heading { grid-column: 1 / -1; }
    .heading a { display: none; }
    .with-details > :global(.panel) { grid-column: 2; grid-row: 2 / span 2; }
    .preview { grid-column: 1; }
  }
</style>
