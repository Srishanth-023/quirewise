<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { t } from '../lib/i18n';
  import { ipc, onLaunch, toAppError, type Launch, type RecentFile } from '../lib/ipc/client';
  import { listenForDrops } from '../lib/dnd';
  import { interpretKey, isInteractive } from '../lib/shortcuts';
  import CommandPalette from '../lib/components/CommandPalette/CommandPalette.svelte';
  import { buildCommands } from '../lib/components/CommandPalette/buildCommands';
  import Settings from '../lib/features/settings/View.svelte';
  import Recipes from '../lib/features/recipes/View.svelte';
  import CatalogView from '../lib/features/tools/CatalogView.svelte';
  import JobsView from '../lib/features/jobs/JobsView.svelte';
  import { recipes } from '../lib/features/recipes/recipes.svelte';
  import Shortcuts from '../lib/features/shortcuts/View.svelte';
  import { files } from '../lib/stores/files.svelte';
  import { jobs } from '../lib/stores/jobs.svelte';
  import { settings } from '../lib/stores/settings.svelte';
  import { toasts } from '../lib/stores/toasts.svelte';
  import { tools } from '../lib/stores/tools.svelte';
  import { toolOptions } from '../lib/stores/options.svelte';
  import { runsWithoutFiles } from '../lib/forms/toolForms';
  import About from './shell/About.svelte';
  import CancelDialog from './shell/CancelDialog.svelte';
  import Home from './shell/Home.svelte';
  import Legal from './shell/Legal.svelte';
  import type { Route } from './shell/Nav.svelte';
  import Shell from './shell/Shell.svelte';
  import Workspace from './shell/Workspace.svelte';
  import licenseText from '../../../../../LICENSE?raw';
  import privacyText from '../../../../../docs/legal/PRIVACY.md?raw';
  import termsText from '../../../../../docs/legal/TERMS.md?raw';
  const legalText = { license: licenseText, privacy: privacyText, terms: termsText };

  let route = $state<Route>('home');
  let navOpen = $state(false);
  let main = $state<HTMLElement>();
  let paletteOpen = $state(false);
  let shortcutsOpen = $state(false);
  let confirmCancel = $state(false);
  let dragging = $state(false);
  let recent = $state<RecentFile[]>([]);

  const dialogOpen = $derived(paletteOpen || shortcutsOpen || confirmCancel);
  const inWorkspace = $derived(files.entries.length > 0 || !!tools.selected || jobs.running || jobs.results.length > 0);
  const withoutFiles = $derived.by(() => {
    void toolOptions.edits;
    const tool = tools.selected;
    return tool ? runsWithoutFiles(tool.id, toolOptions.values(tool)) : false;
  });

  async function pickAndAdd(): Promise<void> {
    if (jobs.running || files.adding) return;
    try {
      const picked = await ipc.pickFiles();
      if (picked.length === 0 || jobs.running) return;
      show('home');
      await files.add(picked);
    } catch (error) {
      toasts.error(toAppError(error));
    }
  }

  async function openPalette(): Promise<void> {
    paletteOpen = true;
    recent = await ipc.recentList().catch(() => []);
  }

  /** Files and a tool named by an Explorer entry, at start or from a second start. */
  function applyLaunch(launch: Launch): void {
    if (launch.files.length === 0 && !launch.tool) return;
    route = 'home';
    if (launch.tool) tools.select(launch.tool);
    if (launch.files.length > 0) void files.add(launch.files);
  }

  function show(next: Route): void {
    route = next;
    navOpen = false;
    void tick().then(() => {
      if (!main) return;
      main.scrollTop = 0;
      main.focus();
    });
  }

  function navigate(next: Route): void {
    if (next === 'home') tools.select(null);
    show(next);
  }

  function selectTool(id: string): void {
    tools.select(id);
    show('home');
  }

  const commands = $derived(
    buildCommands(tools.items, recent, {
      selectTool,
      addFile: (path) => {
        if (jobs.running) return;
        show('home');
        void files.add([path]);
      },
      openFiles: () => void pickAndAdd(),
      showShortcuts: () => (shortcutsOpen = true),
      openSettings: () => show('settings'),
      openTools: () => show('tools'),
      openJobs: () => show('jobs'),
      useRecipe: (id) => {
        show('recipes');
        recipes.chosen = id;
      },
      openAbout: () => show('about'),
      clearFiles: () => { if (!jobs.running && !files.adding) files.clear(); },
    },
    recipes.list),
  );

  function onkeydown(event: KeyboardEvent): void {
    const action = interpretKey(event, {
      dialogOpen,
      jobRunning: jobs.running,
      canRun: route === 'home' && !files.adding && !!tools.selected && (files.entries.length > 0 || withoutFiles),
      focusIsInteractive: isInteractive(document.activeElement),
    });
    if (!action) return;
    event.preventDefault();
    if (action === 'palette') void openPalette();
    else if (action === 'open-files') void pickAndAdd();
    else if (action === 'shortcuts') shortcutsOpen = true;
    else if (action === 'find-in-doc') {
      const searchBox = document.querySelector<HTMLInputElement>('nav [role="searchbox"], main input[type="search"]');
      searchBox?.focus();
    } else if (action === 'save-outputs') {
      const saveBtn = document.querySelector<HTMLButtonElement>('[data-action="save-outputs"]');
      saveBtn?.click();
    } else if (action === 'confirm-cancel' && jobs.current !== null && !jobs.cancelling) confirmCancel = true;
    else if (action === 'run' && tools.selected) void jobs.run(tools.selected);
  }

  async function cancelJob(): Promise<void> {
    confirmCancel = false;
    await jobs.cancel();
  }

  onMount(() => {
    void tools.load();
    void recipes.load();
    void settings.load();
    void ipc.takeLaunch().then(applyLaunch).catch(() => undefined);
    let stopLaunch: (() => void) | undefined;
    void onLaunch(applyLaunch)
      .then((unlisten) => (stopLaunch = unlisten))
      .catch(() => undefined);
    let stop: (() => void) | undefined;
    void listenForDrops({
      onhover: (hovering) => (dragging = hovering),
      ondrop: (paths) => {
        if (jobs.running) return;
        route = 'home';
        void files.add(paths);
      },
    })
      .then((unlisten) => (stop = unlisten))
      // Outside the desktop shell (plain browser during UI work) there is no webview to listen on.
      .catch(() => undefined);
    return () => {
      stop?.();
      stopLaunch?.();
      jobs.stop();
      recipes.stop();
    };
  });
</script>

<svelte:window {onkeydown} />

<Shell {route} {navOpen} bind:main dragging={dragging && !jobs.running} bench={route === 'home' && inWorkspace}
  onroute={navigate} ontool={selectTool} ontoggle={() => (navOpen = !navOpen)}
  onsearch={() => void openPalette()} oncancel={() => (confirmCancel = true)}
>
  {#if route === 'home'}
    {#if !inWorkspace}
      <Home {dragging} onchoose={() => void pickAndAdd()} ontool={selectTool} />
    {:else}
      <Workspace
        {dragging}
        {withoutFiles}
        onadd={() => void pickAndAdd()}
        oncancel={() => (confirmCancel = true)}
        onanother={() => void openPalette()}
      />
    {/if}
  {:else if route === 'tools'}
    <CatalogView ontool={selectTool} />
  {:else if route === 'jobs'}
    <JobsView onbrowse={() => navigate('tools')} onworkspace={() => show('home')} oncancel={() => (confirmCancel = true)} />
  {:else if route === 'recipes'}
    <Recipes />
  {:else if route === 'settings'}
    <Settings />
  {:else if route === 'about'}
    <About />
  {:else}
    <Legal title={t(`nav.${route}`)} body={legalText[route]} />
  {/if}
</Shell>

<CommandPalette open={paletteOpen} {commands} onclose={() => (paletteOpen = false)} />
<Shortcuts open={shortcutsOpen} onclose={() => (shortcutsOpen = false)} />
<CancelDialog open={confirmCancel} onclose={() => (confirmCancel = false)} onconfirm={() => void cancelJob()} />
