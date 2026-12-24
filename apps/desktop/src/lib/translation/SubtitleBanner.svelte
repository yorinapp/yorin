<script lang="ts">
  import LoaderCircle from '@lucide/svelte/icons/loader-circle';
  import TriangleAlert from '@lucide/svelte/icons/triangle-alert';
  import X from '@lucide/svelte/icons/x';
  import { failureText } from './format';
  import type { SubtitleTranslation } from './subtitles.svelte';

  /** The translation's progress over the player, and "Translated up to 12:40 · Retry" when it stopped early. */
  let { job }: { job: SubtitleTranslation } = $props();
</script>

{#if job.phase === 'running' || job.phase === 'failed'}
  <div class="banner" class:failed={job.phase === 'failed'} role="status" aria-live="polite">
    {#if job.phase === 'running'}
      <LoaderCircle size={15} class="spin" />
      <span>Translating subtitles{job.total ? ` · ${job.percent}%` : '…'}</span>
      <button onclick={() => void job.cancel()}>Cancel</button>
    {:else}
      <TriangleAlert size={15} />
      <span class="msg">
        <strong>{job.upToLine}</strong>
        <small>{failureText(job.error?.code ?? '', job.error?.message ?? '')}</small>
      </span>
      <button class="retry" onclick={() => void job.retry()}>Retry</button>
      <button class="x" aria-label="Dismiss" onclick={() => job.dismiss()}><X size={14} /></button>
    {/if}
  </div>
{/if}

<style>
  .banner {
    position: absolute;
    left: 50%;
    bottom: 128px;
    z-index: 5;
    display: flex;
    align-items: center;
    gap: 10px;
    max-width: min(560px, 90%);
    transform: translateX(-50%);
    padding: 9px 14px;
    border-radius: 12px;
    background: rgb(24 24 30 / 0.92);
    border: 1px solid rgb(255 255 255 / 0.1);
    color: #fff;
    font: 500 13px/1.3 var(--font-sans);
    box-shadow: 0 10px 30px rgb(0 0 0 / 0.4);
  }
  .banner.failed {
    border-color: rgb(255 159 10 / 0.5);
  }
  .msg {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  small {
    font-size: 11.5px;
    color: rgb(255 255 255 / 0.65);
  }
  button {
    border: 0;
    background: transparent;
    color: rgb(255 255 255 / 0.75);
    font: 600 12.5px/1 var(--font-sans);
    cursor: pointer;
  }
  .retry {
    padding: 6px 12px;
    border-radius: 8px;
    background: #ff375f;
    color: #fff;
  }
  :global(.spin) {
    animation: spin 0.9s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
</style>
