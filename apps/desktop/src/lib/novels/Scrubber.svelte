<script lang="ts">
  /**
   * The reader's scrubber: a thin track with chapter ticks, a thumb, and a tooltip naming what is under the pointer
   * (the chapter, for a whole book). While dragging only the tooltip moves; the position is committed on release,
   * so a drag across chapters opens one chapter, not every one it passes.
   */
  let {
    value,
    ticks = [],
    label,
    tip,
    oncommit,
  }: {
    /** 0..1 */
    value: number;
    /** Tick positions, 0..1. */
    ticks?: number[];
    label: string;
    /** The tooltip for a position (0..1). */
    tip: (v: number) => string;
    oncommit: (v: number) => void;
  } = $props();

  let hover = $state<number | null>(null);
  let drag = $state<number | null>(null);
  const shown = $derived(drag ?? value);
  const at = $derived(drag ?? hover);
  let box = $state<HTMLDivElement>();

  function onMove(e: PointerEvent) {
    if (!box) return;
    const r = box.getBoundingClientRect();
    hover = Math.min(1, Math.max(0, (e.clientX - r.left) / (r.width || 1)));
  }
</script>

<div
  class="scrub"
  bind:this={box}
  role="presentation"
  onpointermove={onMove}
  onpointerleave={() => (hover = null)}
  style:--pct="{shown * 100}%"
>
  <div class="track" aria-hidden="true">
    <i class="fill"></i>
    {#each ticks as t (t)}<i class="tick" style:left="{t * 100}%"></i>{/each}
  </div>
  <input
    type="range"
    min="0"
    max="1"
    step="0.0005"
    value={shown}
    aria-label={label}
    aria-valuetext={tip(shown)}
    oninput={(e) => (drag = Number(e.currentTarget.value))}
    onchange={(e) => {
      const v = Number(e.currentTarget.value);
      drag = null;
      oncommit(v);
    }}
    onblur={() => (drag = null)}
  />
  {#if at !== null}
    <span class="tip" style:left="clamp(60px, {at * 100}%, calc(100% - 60px))">{tip(at)}</span>
  {/if}
</div>

<style>
  .scrub {
    position: relative;
    flex: 1;
    height: 28px;
    display: flex;
    align-items: center;
  }
  .track {
    position: absolute;
    left: 0;
    right: 0;
    height: 4px;
    border-radius: 2px;
    background: color-mix(in srgb, var(--ink) 16%, transparent);
    pointer-events: none;
  }
  .fill {
    position: absolute;
    inset: 0 auto 0 0;
    width: var(--pct);
    border-radius: 2px;
    background: var(--color-primary);
  }
  .tick {
    position: absolute;
    top: -2px;
    bottom: -2px;
    width: 1.5px;
    margin-left: -0.75px;
    background: color-mix(in srgb, var(--bg) 80%, var(--ink));
    border-radius: 1px;
    opacity: 0.9;
  }
  input {
    position: relative;
    width: 100%;
    margin: 0;
    height: 28px;
    appearance: none;
    -webkit-appearance: none;
    background: transparent;
    cursor: pointer;
  }
  input::-webkit-slider-runnable-track {
    height: 4px;
    background: transparent;
  }
  input::-moz-range-track {
    height: 4px;
    background: transparent;
  }
  input::-webkit-slider-thumb {
    -webkit-appearance: none;
    width: 14px;
    height: 14px;
    margin-top: -5px;
    border-radius: 50%;
    background: var(--color-primary);
    box-shadow:
      0 1px 4px rgb(0 0 0 / 0.3),
      0 0 0 2px color-mix(in srgb, var(--bg) 70%, transparent);
    transition: transform var(--dur-fast) var(--ease-out);
  }
  input:active::-webkit-slider-thumb {
    transform: scale(1.2);
  }
  input::-moz-range-thumb {
    width: 14px;
    height: 14px;
    border: none;
    border-radius: 50%;
    background: var(--color-primary);
  }
  input:focus-visible {
    outline: none;
  }
  input:focus-visible::-webkit-slider-thumb {
    box-shadow: 0 0 0 3px var(--color-focus);
  }
  .tip {
    position: absolute;
    bottom: 30px;
    transform: translateX(-50%);
    max-width: 280px;
    padding: 4px 9px;
    border-radius: var(--radius-sm);
    background: var(--color-card);
    color: var(--color-text);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--shadow-3);
    font: 600 12px var(--font-sans);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
    pointer-events: none;
  }
</style>
