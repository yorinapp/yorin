<script lang="ts">
  import LoaderCircle from '@lucide/svelte/icons/loader-circle';
  import type { MangaTranslation, Placed } from './pages.svelte';
  import { translation } from '../store.svelte';
  import { fontStack } from './style';
  import { fitBlock, type BlockFit } from './blocks';

  /**
   * The translation of one page, over its image: each balloon's original text is covered with the balloon's own
   * colour and the translation is lettered on it, sized by the core (`fit_text`) and scaled with the page. The
   * browser does the shaping, so right-to-left scripts and ligatures are right. Original shows the page untouched.
   */
  let { mt, src }: { mt: MangaTranslation; src: string } = $props();

  /**
   * The core sizes the lettering for an average font; the font in use may be wider. Shrinks it until the text fits its
   * box (a few percent at a time), so words are never cut and nothing spills out of the balloon.
   */
  function fit(node: HTMLElement, _text: string) {
    const run = () => {
      const span = node.firstElementChild as HTMLElement | null;
      if (!span) return;
      let k = 1;
      node.style.setProperty('--k', '1');
      // The start size may be far too big (the original's size): get close in a few steps, then a few percent at a time.
      for (let i = 0; i < 6; i++) {
        const r = Math.min(
          node.clientWidth / Math.max(1, span.scrollWidth),
          node.clientHeight / Math.max(1, span.offsetHeight),
        );
        if (r >= 1) break;
        k *= Math.max(0.2, r) * 0.98;
        node.style.setProperty('--k', String(k));
      }
      for (let i = 0; i < 40; i++) {
        if (span.scrollWidth <= node.clientWidth + 1 && span.offsetHeight <= node.clientHeight + 1) break;
        k *= 0.93;
        node.style.setProperty('--k', String(k));
      }
    };
    run();
    const ro = new ResizeObserver(run);
    ro.observe(node);
    return {
      update: run,
      destroy: () => ro.disconnect(),
    };
  }

  const st = $derived(mt.stateOf(src));
  const showing = $derived(mt.active && mt.show === 'translated');
  const waiting = $derived(
    showing && !!st && (st.phase === 'queued' || st.phase === 'reading' || st.phase === 'translating'),
  );
  /** The book face of narration boxes, unless a font is chosen in Settings. */
  const serif = fontStack('serif');
  const custom = $derived(!!translation.settings?.mangaFont?.trim());
  const family = $derived(fontStack(translation.settings?.mangaFont ?? ''));
  /** The font size to start from, in page pixels: a fixed size, or the original's thickness (never larger); shrunk to fit. */
  const startSize = (b: Placed) => {
    const fixed = mt.style.fixed;
    if (fixed > 0) return (fixed * Math.max(1, st?.width ?? 390)) / 390;
    return (
      (b.letter && Number.isFinite(b.letter.maxFont) && b.letter.maxFont > 0 && mt.style.size === 1
        ? b.letter.maxFont
        : b.fontSize) * mt.style.size
    );
  };
  /** Text widths by the real font, in page pixels at the given size (the same canvas serves every measurement). */
  let canvas: CanvasRenderingContext2D | null = null;
  const measureWith = (face: string, strokePx: number) => (line: string, size: number) => {
    canvas ??= document.createElement('canvas').getContext('2d');
    if (!canvas) return line.length * size * 0.55;
    canvas.font = `${mt.style.weight} ${size}px ${face}`;
    return canvas.measureText(line).width + 2 * strokePx;
  };
  /**
   * A block with no closed balloon (screentone caption, free text; items 19 to 21): one size for all its lines, from
   * the original line height ("Like the original") or the reader's fixed size, shrunk and re-wrapped by the real
   * font's widths until it fits the room, never under 0.45 x the original, and clipped to the room beyond that.
   */
  function blockFit(b: Placed): BlockFit | null {
    const lt = b.letter;
    if (!lt?.block || b.translated === null) return null;
    const w = Math.max(1, st?.width ?? 1);
    const h = Math.max(1, st?.height ?? 1);
    const fixed = mt.style.fixed > 0 ? (mt.style.fixed * w) / 390 : null;
    const face = lt.narration && !custom ? serif : family;
    const L = Math.max(1, lt.thickness);
    return fitBlock(b.translated, lt.box.w * w, lt.box.h * h, L, measureWith(face, lt.strokePx), {
      fixedSize: fixed ?? L * mt.style.size,
    });
  }
  const inkOf = (b: Placed) =>
    mt.style.ink === 'white'
      ? '#f5f5f5'
      : mt.style.ink === 'black'
        ? '#111'
        : mt.style.colors === 'plain'
          ? (b.letter?.plain ?? b.fg)
          : (b.letter?.color ?? b.fg);
</script>

{#if mt.active}
  <div class="layer" style:font-family={family} style:font-weight={mt.style.weight}>
    {#if showing && st}
      <!-- Two passes: clear every balloon first, then letter them (joined balloons share one inside). -->
      {#each st.balloons as b (b.id)}
        {#if b.translated !== null && !b.letter?.skip}
          {#if b.letter?.patchUrl}
            {@const lt = b.letter}
            <img
              class="patch"
              alt=""
              src={lt.patchUrl}
              style:left="{lt.patch.x * 100}%"
              style:top="{lt.patch.y * 100}%"
              style:width="{lt.patch.w * 100}%"
              style:height="{lt.patch.h * 100}%"
            />
          {:else if !b.letter}
            <div
              class="cover"
              style:left="{b.cover.x * 100}%"
              style:top="{b.cover.y * 100}%"
              style:width="{b.cover.w * 100}%"
              style:height="{b.cover.h * 100}%"
              style:background={b.bg}
            ></div>
          {/if}
        {/if}
      {/each}
      {#each st.balloons as b (b.id)}
        {#if b.translated !== null && !b.letter?.skip}
          {@const lt = b.letter}
          {@const box = lt ? lt.box : b}
          {@const forced = mt.style.ink !== 'auto'}
          {#if lt?.block}
            {@const fit = blockFit(b)}
            {#if fit}
              <div
                class="block"
                class:outlined={!!lt.stroke && !forced && mt.style.colors === 'page'}
                dir={b.rtl ? 'rtl' : 'ltr'}
                style:left="{box.x * 100}%"
                style:top="{box.y * 100}%"
                style:width="{box.w * 100}%"
                style:height="{box.h * 100}%"
                style:color={inkOf(b)}
                style:font-family={lt.narration && !custom ? serif : undefined}
                style:--stroke={lt.stroke
                  ? `${((2 * lt.strokePx) / Math.max(1, st?.height ?? 1)) * 100}cqh ${lt.stroke.color}`
                  : undefined}
                style:font-size="{(fit.size / Math.max(1, st?.height ?? 1)) * 100}cqh"
                data-balloon={b.id}
              >
                {#each fit.lines as line, i (i)}<div>{line}</div>{/each}
              </div>
            {/if}
          {:else}
            <div
              class="balloon"
              class:outlined={!!lt?.stroke && !forced && mt.style.colors === 'page'}
              dir={b.rtl ? 'rtl' : 'ltr'}
              style:left="{box.x * 100}%"
              style:top="{box.y * 100}%"
              style:width="{box.w * 100}%"
              style:height="{box.h * 100}%"
              style:color={inkOf(b)}
              style:font-family={lt?.narration && !custom ? serif : undefined}
              style:font-stretch={family.startsWith('"Arial Narrow"') ? 'condensed' : undefined}
              style:--stroke={lt?.stroke ? `${lt.stroke.em}em ${lt.stroke.color}` : undefined}
              style:font-size="calc({(startSize(b) / Math.max(1, st?.height ?? 1)) * 100}cqh * var(--k, 1))"
              data-balloon={b.id}
              use:fit={b.translated}
            >
              <span>{b.translated}</span>
            </div>
          {/if}
        {/if}
      {/each}
    {/if}
    {#if waiting && mt.style.blur}
      <div class="blur" aria-hidden="true">
        <LoaderCircle size={22} class="spin" />
        <span>{st?.phase === 'reading' ? 'Reading the page…' : 'Translating…'}</span>
      </div>
    {:else if waiting}
      <div class="chip" role="status"><LoaderCircle size={13} class="spin" /> Translating…</div>
    {/if}
    {#if showing && st && (st.phase === 'failed' || st.phase === 'needsData')}
      <button
        class="chip warn"
        onclick={() => (st.phase === 'needsData' ? mt.promptData++ : mt.retranslatePage(src))}
      >
        {st.phase === 'needsData' ? 'Needs a download' : 'Part of this page was not translated · Retry'}
      </button>
    {/if}
  </div>
{/if}

<style>
  .layer {
    position: absolute;
    inset: 0;
    container-type: size;
    pointer-events: none;
    overflow: hidden;
  }
  .cover {
    position: absolute;
    border-radius: 22%;
  }
  .balloon {
    position: absolute;
    display: grid;
    place-items: center;
    box-sizing: border-box;
    text-align: center;
    line-height: 1.15;
    text-wrap: balance;
    overflow-wrap: normal;
  }
  .block {
    position: absolute;
    display: flex;
    flex-direction: column;
    justify-content: center;
    align-items: center;
    box-sizing: border-box;
    overflow: hidden;
    text-align: center;
    line-height: 1.12;
    white-space: nowrap;
  }
  .block.outlined,
  .balloon.outlined {
    paint-order: stroke fill;
    -webkit-text-stroke: var(--stroke);
  }
  .patch {
    position: absolute;
    max-width: none;
  }
  .balloon span {
    display: block;
    max-width: 100%;
  }
  .blur {
    position: absolute;
    inset: 0;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 10px;
    backdrop-filter: blur(22px) saturate(0.9);
    background: rgb(0 0 0 / 0.18);
    color: #fff;
    font: 600 13px/1 var(--font-sans);
    text-shadow: 0 1px 6px rgb(0 0 0 / 0.5);
  }
  .chip {
    position: absolute;
    top: 10px;
    left: 50%;
    transform: translateX(-50%);
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 6px 12px;
    border: 0;
    border-radius: 999px;
    background: rgb(24 24 30 / 0.9);
    color: #fff;
    font: 600 12px/1 var(--font-sans);
    pointer-events: auto;
  }
  .chip.warn {
    cursor: pointer;
    background: rgb(160 90 0 / 0.95);
  }
  :global(.layer .spin) {
    animation: mt-spin 0.9s linear infinite;
  }
  @keyframes mt-spin {
    to {
      transform: rotate(360deg);
    }
  }
</style>
