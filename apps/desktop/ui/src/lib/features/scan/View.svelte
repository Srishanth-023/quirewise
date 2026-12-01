<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { t } from '../../i18n';
  import Button from '../../components/Button/Button.svelte';
  import Dialog from '../../components/Dialog/Dialog.svelte';
  import Icon from '../../components/Icon.svelte';
  import { ipc, toAppError } from '../../ipc/client';
  import { files } from '../../stores/files.svelte';
  import { toasts } from '../../stores/toasts.svelte';
  import { tools } from '../../stores/tools.svelte';

  let scanner = $state<'checking' | 'ready' | 'missing' | 'unavailable'>('checking');
  let scanning = $state(false);
  let cameraOpen = $state(false);
  let cameraReady = $state(false);
  let captures = $state<string[]>([]);
  let saving = $state(false);
  let pendingCapture: Promise<void> | undefined;
  let video: HTMLVideoElement | undefined = $state();
  let stream: MediaStream | undefined;
  let cameraSession = 0;

  onMount(() => {
    void ipc
      .scanAvailable()
      .then((found) => (scanner = found ? 'ready' : 'missing'))
      .catch(() => (scanner = 'unavailable'));
    return stopCamera;
  });

  /** The picture goes in the work list and the tool that makes the PDF is chosen. */
  async function useFiles(paths: string[]): Promise<void> {
    await files.add(paths);
    tools.select('scan-to-pdf');
  }

  async function scan(): Promise<void> {
    scanning = true;
    try {
      const path = await ipc.scanAcquire();
      if (path) await useFiles([path]);
    } catch (error) {
      toasts.error(toAppError(error));
    } finally {
      scanning = false;
    }
  }

  async function openCamera(): Promise<void> {
    const session = ++cameraSession;
    captures = [];
    cameraOpen = true;
    cameraReady = false;
    try {
      const next = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } });
      await tick();
      if (session !== cameraSession) {
        next.getTracks().forEach((track) => track.stop());
        return;
      }
      stream = next;
      if (video) {
        video.srcObject = stream;
        await video.play();
      }
      if (session === cameraSession) cameraReady = true;
    } catch {
      if (session !== cameraSession) return;
      stopCamera();
      cameraOpen = false;
      toasts.info(t('scan.cameraError'));
    }
  }

  function stopCamera(): void {
    cameraSession += 1;
    stream?.getTracks().forEach((track) => track.stop());
    stream = undefined;
    cameraReady = false;
  }

  async function closeCamera(): Promise<void> {
    if (!cameraOpen) return;
    stopCamera();
    cameraOpen = false;
    await pendingCapture;
    if (captures.length > 0) await useFiles(captures);
  }

  function capture(): void {
    if (!video || !cameraReady || saving) return;
    const canvas = document.createElement('canvas');
    canvas.width = video.videoWidth;
    canvas.height = video.videoHeight;
    canvas.getContext('2d')?.drawImage(video, 0, 0);
    const base64 = canvas.toDataURL('image/png').split(',')[1] ?? '';
    saving = true;
    pendingCapture = ipc.saveCapture(base64)
      .then((path) => { captures.push(path); })
      .catch((error: unknown) => toasts.error(toAppError(error)))
      .finally(() => { saving = false; });
  }

  const offered = $derived(tools.items.some((tool) => tool.id === 'scan-to-pdf'));
  const hasCamera = typeof navigator !== 'undefined' && !!navigator.mediaDevices?.getUserMedia;
</script>

{#if offered}
  <section class="scan" aria-labelledby="scan-title">
    <h2 id="scan-title"><Icon name="scan" size={20} /> {t('scan.title')}</h2>
    <div class="row">
      <Button disabled={scanner !== 'ready' || scanning} onclick={() => void scan()}>
        {scanning ? t('scan.scanning') : t('scan.scanner')}
      </Button>
      {#if hasCamera}
        <Button disabled={scanning || saving} onclick={() => void openCamera()}><Icon name="camera" /> {t('scan.camera')}</Button>
      {/if}
    </div>
    <div class="hint" role="status">
      {#if scanner === 'checking'}{t('scan.checking')}
      {:else if scanner === 'missing'}{t('scan.noScanner')}
      {:else if scanner === 'unavailable'}{t('scan.unavailable')}{/if}
    </div>
  </section>

  <Dialog open={cameraOpen} title={t('scan.cameraTitle')} onclose={() => void closeCamera()} wide>
    <video bind:this={video} playsinline muted aria-label={t('scan.preview')}></video>
    <p class="hint" role="status">{t('scan.taken', { count: captures.length })}</p>
    <p class="hint">{t('scan.help')}</p>
    <div class="row">
      <Button variant="primary" disabled={!cameraReady || saving} onclick={capture}>
        {t(saving ? 'scan.saving' : 'scan.take')}
      </Button>
      <Button onclick={() => void closeCamera()}>{t('scan.done')}</Button>
    </div>
  </Dialog>
{/if}

<style>
  .scan {
    padding: var(--space-5);
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  h2 {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    margin: 0 0 var(--space-4);
  }
  .row {
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-3);
  }
  .hint {
    margin: var(--space-3) 0;
    color: var(--text-muted);
  }
  video {
    width: 100%;
    max-height: 50vh;
    background: var(--bg);
    border-radius: var(--radius-control);
  }
  .scan .hint:empty { display: none; }
</style>
