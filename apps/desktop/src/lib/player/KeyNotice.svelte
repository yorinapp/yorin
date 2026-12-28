<script lang="ts">
  import Volume1 from '@lucide/svelte/icons/volume-1';
  import Volume2 from '@lucide/svelte/icons/volume-2';
  import VolumeX from '@lucide/svelte/icons/volume-x';
  import { fade } from 'svelte/transition';
  import { reducedMotion } from './chrome';

  /**
   * The feedback for a key: volume as a glass pill with its bar and percent, seek and speed as a word, top centre.
   * PlayerView shows it for about a second after the key and fades it (not at all with reduced motion).
   */
  let {
    notice,
    volume,
    maxVolume,
  }: {
    notice: { kind: 'volume' } | { kind: 'text'; text: string } | null;
    volume: number;
    maxVolume: number;
  } = $props();
</script>

{#if notice}
  <div
    class="notice"
    role="status"
    aria-live="polite"
    transition:fade={{ duration: reducedMotion() ? 0 : 160 }}
  >
    {#if notice.kind === 'volume'}
      {#if volume === 0}<VolumeX size={18} />{:else if volume < maxVolume / 2}<Volume1
          size={18}
        />{:else}<Volume2 size={18} />{/if}
      <span class="bar" aria-hidden="true"><span style:width="{(volume / maxVolume) * 100}%"></span></span>
      <strong>{Math.round((volume / maxVolume) * 100)}%</strong>
    {:else}
      <strong>{notice.text}</strong>
    {/if}
  </div>
{/if}

<style>
  .notice {
    position: absolute;
    top: 72px;
    left: calc((100% - var(--panel-space, 0px)) / 2);
    transform: translateX(-50%);
    z-index: 4;
    display: flex;
    align-items: center;
    gap: 12px;
    height: 44px;
    padding: 0 18px;
    border-radius: 22px;
    background: rgb(28 28 34 / 0.78);
    border: 1px solid rgb(255 255 255 / 0.12);
    color: #fff;
    font: 650 14px/1 var(--font-sans);
    font-variant-numeric: tabular-nums;
    pointer-events: none;
  }
  .bar {
    width: 120px;
    height: 4px;
    border-radius: 2px;
    background: rgb(255 255 255 / 0.25);
    overflow: hidden;
  }
  .bar span {
    display: block;
    height: 100%;
    background: #fff;
  }
</style>
