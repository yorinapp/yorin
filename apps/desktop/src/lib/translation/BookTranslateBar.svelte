<script lang="ts">
  import LoaderCircle from '@lucide/svelte/icons/loader-circle';
  import TriangleAlert from '@lucide/svelte/icons/triangle-alert';
  import X from '@lucide/svelte/icons/x';
  import type { BookTranslation, BookView } from './books.svelte';
  import { failureText } from './format';
  import { translation } from './store.svelte';

  /** Original / Translated / Side by side for the open chapter, with progress and "Translated up to paragraph N · Retry". */
  let { job }: { job: BookTranslation } = $props();
  const views: [BookView, string][] = [
    ['original', 'Original'],
    ['translated', 'Translated'],
    ['both', 'Side by side'],
  ];
</script>

{#if job.active}
  <div class="bar" class:failed={job.phase === 'failed'} role="group" aria-label="Chapter translation">
    <div class="status" role="status" aria-live="polite">
      {#if job.phase === 'running'}
        <LoaderCircle size={14} class="spin" />
        <span>Translating the next paragraphs{job.total ? ` · ${job.percent}%` : '…'}</span>
      {:else if job.phase === 'failed'}
        <TriangleAlert size={14} />
        <span class="msg">
          <strong>{job.upToLine}</strong>
          <small>{failureText(job.error?.code ?? '', job.error?.message ?? '')}</small>
        </span>
        <button class="retry" onclick={() => void job.retry()}>Retry</button>
      {:else}
        <span>Translated into {translation.name(translation.target)}</span>
      {/if}
    </div>
    <div class="seg" role="radiogroup" aria-label="Show">
      {#each views as [id, label] (id)}
        <button
          role="radio"
          aria-checked={job.view === id}
          class:on={job.view === id}
          onclick={() => void job.setView(id)}
        >
          {label}
        </button>
      {/each}
    </div>
    <button class="x" aria-label="Stop translating" title="Stop translating" onclick={() => void job.off()}>
      <X size={14} />
    </button>
  </div>
{/if}

<style>
  .bar {
    position: fixed;
    left: 50%;
    bottom: 84px;
    z-index: 30;
    display: flex;
    align-items: center;
    gap: 14px;
    max-width: min(680px, 92vw);
    transform: translateX(-50%);
    padding: 8px 10px 8px 14px;
    border-radius: 14px;
    background: rgb(24 24 30 / 0.94);
    border: 1px solid rgb(255 255 255 / 0.1);
    color: #fff;
    font: 500 12.5px/1.3 var(--font-sans);
    box-shadow: 0 10px 30px rgb(0 0 0 / 0.4);
  }
  .bar.failed {
    border-color: rgb(255 159 10 / 0.5);
  }
  .status {
    display: flex;
    align-items: center;
    gap: 8px;
    min-width: 0;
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
  .seg {
    display: flex;
    padding: 3px;
    border-radius: 10px;
    background: rgb(255 255 255 / 0.08);
  }
  .seg button {
    padding: 6px 12px;
    border-radius: 8px;
    color: rgb(255 255 255 / 0.75);
  }
  .seg button.on {
    background: rgb(255 255 255 / 0.2);
    color: #fff;
  }
  button {
    border: 0;
    background: transparent;
    font: 600 12.5px/1 var(--font-sans);
    cursor: pointer;
    color: inherit;
  }
  .retry {
    padding: 6px 12px;
    border-radius: 8px;
    background: #ff375f;
    color: #fff;
  }
  .x {
    display: grid;
    place-items: center;
    width: 28px;
    height: 28px;
    border-radius: 8px;
    color: rgb(255 255 255 / 0.7);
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
