<script lang="ts">
  import { remainingText, sectionAt, sectionFill, seekSections } from './chrome';
  import { formatTime, type PlayerModel } from './model.svelte';

  /**
   * The iOS seek bar on desktop: elapsed · track · remaining. The fill follows `livePosition` every frame;
   * hovering shows a card with the time and the segment's name (no frame: the engines offer no thumbnails); dragging scrubs and seeks on
   * release; the wheel steps 5 s.
   */
  let {
    model,
    live = true,
    marks = [],
  }: {
    model: PlayerModel;
    live?: boolean;
    marks?: { start: number; end: number; label: string }[];
  } = $props();

  let track = $state<HTMLDivElement>();
  let now = $state(0);
  let hover = $state<number | null>(null);
  let drag = $state<number | null>(null);

  // Animate only while time moves and the bar is on screen; otherwise it costs nothing.
  $effect(() => {
    if (!live || model.paused || model.buffering || model.phase !== 'ready') return;
    let raf = 0;
    const loop = (t: number) => {
      now = t;
      raf = requestAnimationFrame(loop);
    };
    raf = requestAnimationFrame(loop);
    return () => cancelAnimationFrame(raf);
  });

  const position = $derived(drag ?? model.livePosition(now));
  const fraction = $derived(model.duration > 0 ? Math.min(1, position / model.duration) : 0);
  const sections = $derived(seekSections(marks, model.duration));
  const hoverSection = $derived(hover != null ? sectionAt(sections, hover) : null);

  function at(e: PointerEvent | WheelEvent): number {
    const r = track!.getBoundingClientRect();
    return Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)) * model.duration;
  }

  function down(e: PointerEvent) {
    if (!model.duration) return;
    track!.setPointerCapture(e.pointerId);
    drag = at(e);
  }

  function move(e: PointerEvent) {
    hover = model.duration ? at(e) : null;
    if (drag != null) drag = at(e);
  }

  function up() {
    if (drag == null) return;
    void model.seek(drag);
    drag = null;
  }

  function wheel(e: WheelEvent) {
    e.preventDefault();
    void model.seek(Math.sign(e.deltaY || e.deltaX) * -5, true);
  }
</script>

<div class="seek">
  <span class="time">{formatTime(position)}</span>
  <div
    class="track"
    class:active={drag != null}
    bind:this={track}
    role="slider"
    tabindex="0"
    aria-label="Seek"
    aria-valuemin={0}
    aria-valuemax={Math.round(model.duration)}
    aria-valuenow={Math.round(position)}
    aria-valuetext={formatTime(position)}
    onpointerdown={down}
    onpointermove={move}
    onpointerup={up}
    onpointerleave={() => (hover = null)}
    onwheel={wheel}
  >
    <div class="rail">
      {#each sections as s (s.start)}
        <div
          class="section"
          class:marked={s.label}
          style:left="{(s.start / (model.duration || 1)) * 100}%"
          style:width="{((s.end - s.start) / (model.duration || 1)) * 100}%"
        >
          <div class="inner">
            <div class="buffered" style:transform="scaleX({sectionFill(s, model.buffered)})"></div>
            <div class="fill" style:transform="scaleX({sectionFill(s, position)})"></div>
          </div>
        </div>
      {/each}
    </div>
    <div class="knob" style:left="{fraction * 100}%"></div>
    {#if hover != null && drag == null}
      <div class="card" style:left="{(hover / model.duration) * 100}%">
        {formatTime(hover)}{#if hoverSection?.label}<span class="dot">·</span>{hoverSection.label}{/if}
      </div>
    {/if}
  </div>
  <span class="time end">{remainingText(model.duration, position)}</span>
</div>

<style>
  .seek {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  .time {
    min-width: 52px;
    font: 600 12px/1 var(--font-sans);
    font-variant-numeric: tabular-nums;
    color: #fff;
  }
  .end {
    text-align: right;
  }
  .track {
    position: relative;
    flex: 1;
    height: 22px;
    display: flex;
    align-items: center;
    cursor: pointer;
    touch-action: none;
    border-radius: 4px;
  }
  .track:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 2px;
  }
  .rail {
    position: relative;
    width: 100%;
    height: 4px;
    transition: height var(--dur-fast) var(--ease-out);
  }
  .track:hover .rail,
  .track.active .rail {
    height: 6px;
  }
  /* Each section is its own bar with a 2 px gap before the next: the marked ones (opening, ending) read as parts. */
  .section {
    position: absolute;
    top: 0;
    bottom: 0;
    padding-right: 2px;
    box-sizing: border-box;
  }
  .section:last-child {
    padding-right: 0;
  }
  .inner {
    position: relative;
    height: 100%;
    border-radius: 2px;
    background: rgb(255 255 255 / 0.22);
    overflow: hidden;
  }
  .buffered,
  .fill {
    position: absolute;
    inset: 0;
    transform-origin: left;
  }
  .buffered {
    background: rgb(255 255 255 / 0.28);
  }
  .fill {
    background: var(--mode-accent, #0a84ff);
  }
  .knob {
    position: absolute;
    top: 50%;
    width: 14px;
    height: 14px;
    margin: -7px 0 0 -7px;
    border-radius: 50%;
    background: #fff;
    box-shadow: 0 1px 6px rgb(0 0 0 / 0.45);
    transform: scale(0.6);
    opacity: 0;
    transition:
      transform var(--dur-fast) var(--ease-out),
      opacity var(--dur-fast) var(--ease-out);
  }
  .track:hover .knob,
  .track.active .knob,
  .track:focus-visible .knob {
    transform: scale(1);
    opacity: 1;
  }
  .card {
    position: absolute;
    bottom: 28px;
    transform: translateX(-50%);
    padding: 6px 10px;
    border-radius: 9px;
    background: rgb(18 18 22 / 0.9);
    border: 1px solid rgb(255 255 255 / 0.12);
    font: 600 12px/1 var(--font-sans);
    font-variant-numeric: tabular-nums;
    color: #fff;
    pointer-events: none;
    white-space: nowrap;
  }
  .dot {
    margin: 0 5px;
    color: rgb(255 255 255 / 0.6);
  }
  @media (prefers-reduced-motion: reduce) {
    .rail,
    .knob {
      transition: none;
    }
  }
</style>
