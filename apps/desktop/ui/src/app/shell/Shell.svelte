<script lang="ts">
  import type { Snippet } from 'svelte';
  import { t } from '../../lib/i18n';
  import Toast from '../../lib/components/Toast/Toast.svelte';
  import Header from './Header.svelte';
  import Nav, { type Route } from './Nav.svelte';
  import StatusBar from './StatusBar.svelte';

  interface Props {
    route: Route;
    navOpen: boolean;
    dragging: boolean;
    /** True while the three-pane workspace shows: it fills the main area edge to edge. */
    bench?: boolean;
    main?: HTMLElement;
    onroute: (route: Route) => void;
    ontool: (id: string) => void;
    ontoggle: () => void;
    onsearch: () => void;
    oncancel: () => void;
    children: Snippet;
  }

  let { route, navOpen, dragging, bench = false, main = $bindable(), onroute, ontool, ontoggle, onsearch, oncancel, children }: Props = $props();
</script>

<div class="shell">
  <Header {route} {navOpen} {ontoggle} {onsearch} {onroute} />
  <Nav {route} open={navOpen} {onroute} {ontool} />
  <main class="main" class:bench tabindex="-1" bind:this={main}>
    <div class="content" class:bench class:secondary={route !== 'home'}>
      {@render children()}
    </div>
  </main>
  <StatusBar showCancel={route !== 'home'} {oncancel} />
</div>

{#if dragging}
  <div class="overlay" aria-hidden="true"><p>{t('drop.overlay')}</p></div>
{/if}

<Toast />

<style>
  .shell {
    --workspace-gutter: clamp(16px, 3vw, 48px);
    display: grid;
    grid-template: 'nav toolbar' auto 'nav main' minmax(0, 1fr) 'nav status' auto / clamp(216px, 17vw, 248px) minmax(0, 1fr);
    height: 100%;
  }
  .shell > :global(.nav) {
    grid-area: nav;
  }
  .main {
    grid-area: main;
    min-width: 0;
    overflow: auto;
    scroll-padding-block: var(--space-5);
  }
  .main:focus-visible { outline-offset: -2px; }
  .content {
    max-width: 1440px;
    margin-inline: auto;
    padding: var(--space-7) var(--workspace-gutter);
  }
  .secondary { max-width: 1120px; }
  @media (min-width: 1060px) {
    .main.bench { overflow: hidden; }
    .content.bench { max-width: none; height: 100%; padding: 0; }
  }
  .secondary :global(h1) {
    margin: 0 0 var(--space-5);
    font-size: var(--text-display);
    letter-spacing: -0.025em;
  }
  .overlay {
    position: fixed;
    inset: 0;
    display: grid;
    place-items: center;
    background: var(--selection);
    opacity: 0.92;
    pointer-events: none;
    z-index: 5;
  }
  .overlay p {
    margin: 0;
    padding: var(--space-6) var(--space-8);
    border: 2px dashed var(--accent);
    border-radius: var(--radius-panel);
    background: var(--surface);
    font-size: var(--text-lg);
  }
  @media (max-width: 719px) {
    .shell {
      grid-template: 'toolbar' auto 'nav' auto 'main' minmax(0, 1fr) 'status' auto / minmax(0, 1fr);
    }
    .content { padding-block: var(--space-5); }
  }
</style>
