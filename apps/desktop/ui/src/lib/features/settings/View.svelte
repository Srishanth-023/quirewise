<script lang="ts">
  import { t } from '../../i18n';
  import type { Settings } from '../../ipc/client';
  import { settings } from '../../stores/settings.svelte';
  import Components from '../components/View.svelte';
  import Explorer from './Explorer.svelte';

  const themes = ['system', 'light', 'dark'] as const;
  const themeLabel = {
    system: t('settings.theme.system'),
    light: t('settings.theme.light'),
    dark: t('settings.theme.dark'),
  };

  function onTheme(event: Event): void {
    const value = (event.currentTarget as HTMLSelectElement).value as NonNullable<Settings['theme']>;
    void settings.update({ theme: value });
  }

  function onRecent(event: Event): void {
    void settings.update({ remember_recent_files: (event.currentTarget as HTMLInputElement).checked });
  }

  function onAutoDownload(event: Event): void {
    void settings.update({ auto_download: (event.currentTarget as HTMLInputElement).checked });
  }
</script>

<h1 id="settings-title">{t('settings.title')}</h1>
{#if settings.value}
  <section class="preferences" aria-labelledby="settings-title">
    <div class="field">
      <label for="theme">{t('settings.theme')}</label>
      <select id="theme" value={settings.value.theme ?? 'light'} onchange={onTheme}>
        {#each themes as theme (theme)}
          <option value={theme}>{themeLabel[theme]}</option>
        {/each}
      </select>
    </div>
    <div class="field">
      <label class="check">
        <input type="checkbox" checked={settings.value.remember_recent_files ?? true} onchange={onRecent} />
        {t('settings.recent')}
      </label>
      <p class="help">{t('settings.recentHelp')}</p>
    </div>
    <div class="field">
      <label class="check">
        <input type="checkbox" checked={settings.value.auto_download ?? false} onchange={onAutoDownload} />
        {t('settings.autoDownload')}
      </label>
      <p class="help">{t('settings.autoDownloadHelp')}</p>
    </div>
  </section>
{/if}

<Explorer />

<Components />

<style>
  .preferences {
    max-width: 70ch;
    padding: var(--space-5);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  .field {
    margin-bottom: var(--space-5);
    max-width: 60ch;
  }
  .field:last-child { margin-bottom: 0; }
  label {
    display: block;
    margin-bottom: var(--space-2);
    font-weight: 500;
  }
  .check {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    min-height: var(--target-min);
  }
  select {
    min-height: 32px;
    padding: 0 var(--space-3);
    border: 1px solid var(--control-border);
    border-radius: var(--radius-control);
    background: var(--surface);
  }
  .help {
    margin: var(--space-2) 0 0;
    color: var(--text-muted);
  }
</style>
