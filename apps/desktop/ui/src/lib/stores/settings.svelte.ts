import { ipc, toAppError, type Settings } from '../ipc/client';
import { t } from '../i18n';
import { toasts } from './toasts.svelte';

type Theme = NonNullable<Settings['theme']>;

/** Applies the theme to the document. The CSS resolves `system` against Windows. */
export function applyTheme(theme: Theme, root: HTMLElement = document.documentElement): void {
  root.setAttribute('data-theme', theme);
}

class SettingsStore {
  value = $state<Settings | null>(null);

  async load(): Promise<void> {
    try {
      this.value = await ipc.getSettings();
      applyTheme(this.value.theme ?? 'light');
    } catch (error) {
      toasts.error(toAppError(error));
    }
  }

  /** Saves a change and applies it. The previous value is restored when saving fails. */
  async update(change: Partial<Settings>): Promise<void> {
    const previous = this.value;
    if (!previous) return;
    const next = { ...previous, ...change };
    this.value = next;
    try {
      await ipc.saveSettings(next);
      applyTheme(next.theme ?? 'light');
      toasts.info(t('settings.saved'));
    } catch (error) {
      this.value = previous;
      toasts.error(toAppError(error));
    }
  }
}

export const settings = new SettingsStore();
