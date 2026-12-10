<script lang="ts">
  import { t } from '../../lib/i18n';
  import DropZone from '../../lib/components/DropZone/DropZone.svelte';
  import Icon from '../../lib/components/Icon.svelte';
  import Recent from '../../lib/features/recent/View.svelte';
  import Scan from '../../lib/features/scan/View.svelte';
  import { tools, toolName } from '../../lib/stores/tools.svelte';

  interface Props {
    dragging: boolean;
    onchoose: () => void;
    ontool: (id: string) => void;
  }

  let { dragging, onchoose, ontool }: Props = $props();

  const shortcuts = [
    { id: 'merge', icon: 'copy' },
    { id: 'split-ranges', icon: 'scissors' },
    { id: 'compress', icon: 'corners-in' },
    { id: 'images-to-pdf', icon: 'image' },
  ] as const;
  const quickTools = $derived(shortcuts.flatMap(({ id, icon }) => {
    const tool = tools.items.find((item) => item.id === id);
    return tool ? [{ tool, icon, id }] : [];
  }));
</script>

<div class="home">
  <header class="hero">
    <div>
      <h1>{t('home.title')}</h1>
      <p>{t('home.description')}</p>
    </div>
    <span class="privacy-pill">Offline &amp; local</span>
  </header>

  <DropZone active={dragging} {onchoose} />

  {#if quickTools.length > 0}
    <section aria-labelledby="quick-tools">
      <h2 id="quick-tools">{t('home.quickTools')}</h2>
      <ul>
        {#each quickTools as { tool, icon, id } (id)}
          <li>
            <button type="button" onclick={() => ontool(id)}>
              <span class="tool-icon"><Icon name={icon} size={20} /></span>
              <span class="tool-label">
                <strong>{toolName(tool)}</strong>
                <span>{t(`home.tool.${id}`)}</span>
              </span>
              <Icon name="arrow-right" />
            </button>
          </li>
        {/each}
      </ul>
    </section>
  {/if}

  <div class="home-panels" class:with-scan={tools.items.some((tool) => tool.id === 'scan-to-pdf')}>
    <Recent />
    <Scan />
  </div>
</div>

<style>
  .home { display: grid; gap: var(--space-6); max-width: 1120px; margin-inline: auto; }
  .hero { display: flex; flex-wrap: wrap; align-items: flex-start; justify-content: space-between; gap: var(--space-3); }
  .privacy-pill {
    padding: 4px var(--space-3);
    border-radius: var(--radius-pill);
    background: var(--local-badge-bg);
    color: var(--local-badge-text);
    font-size: var(--text-xs);
    font-weight: 600;
  }
  h1 { margin: 0; font-size: clamp(28px, 4vw, var(--text-display)); letter-spacing: -0.025em; }
  h2 { margin: 0 0 var(--space-4); }
  p { margin: var(--space-3) 0 0; color: var(--text-muted); font-size: var(--text-md); }
  ul {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    column-gap: var(--space-6);
    list-style: none;
    padding: 0;
    margin: 0;
    border-block-end: 1px solid var(--border);
  }
  li { display: flex; min-width: 0; }
  button {
    display: flex;
    align-items: center;
    gap: var(--space-4);
    width: 100%;
    min-height: 64px;
    padding: var(--space-3) var(--space-2);
    border: 0;
    border-block-start: 1px solid var(--border);
    border-radius: 0;
    background: transparent;
    text-align: start;
  }
  button:hover { background: var(--accent-surface); }
  .tool-icon {
    display: grid;
    flex: none;
    place-items: center;
    width: 40px;
    height: 40px;
    border: 1px solid var(--control-border);
    border-radius: var(--radius-panel);
    color: var(--accent);
  }
  .tool-label { flex: 1; min-width: 0; color: var(--text-muted); font-size: var(--text-sm); }
  strong { display: block; color: var(--text); font-size: var(--text-base); font-weight: 600; }
  .home-panels { display: grid; align-items: start; gap: var(--space-4); }
  .home-panels.with-scan { grid-template-columns: minmax(0, 1.6fr) minmax(0, 1fr); }
  @media (max-width: 920px) {
    .home-panels.with-scan { grid-template-columns: minmax(0, 1fr); }
  }
  @media (max-width: 530px) {
    ul { grid-template-columns: minmax(0, 1fr); }
  }
</style>
