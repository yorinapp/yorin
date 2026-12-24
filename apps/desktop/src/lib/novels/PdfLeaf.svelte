<script lang="ts">
  import { onDestroy } from 'svelte';
  import type { PdfDocLike, PdfPageLike } from './pdfDoc';
  import type { Rect } from './pdf';

  /**
   * One page of a PDF: a canvas drawn by pdf.js, and over it a transparent text layer so the text can be selected
   * and copied and search hits can be marked. `rect` is the part of the page that is shown (margins trimmed), so
   * the box is `width` × `height` CSS pixels and the page sits shifted inside it. In the scroll layout `lazy`
   * pages draw only while they are near the viewport.
   */
  let {
    doc,
    index,
    scale,
    rect,
    width,
    height,
    filter = 'none',
    text = true,
    lazy = false,
    root,
    hits = [],
    current = -1,
  }: {
    doc: PdfDocLike;
    index: number;
    /** CSS pixels per PDF point. */
    scale: number;
    rect: Rect;
    width: number;
    height: number;
    filter?: string;
    text?: boolean;
    lazy?: boolean;
    /** The scrolling box, for `lazy`. */
    root?: HTMLElement | null;
    /** Text items of this page that match the search, and the one that is the current hit (-1 for none). */
    hits?: number[];
    current?: number;
  } = $props();

  let host = $state<HTMLDivElement>();
  let canvas = $state<HTMLCanvasElement>();
  let layer = $state<HTMLDivElement>();
  let near = $state(false);
  let busy = $state(true);
  let divs: HTMLElement[] = [];
  let token = 0;
  let task: { cancel(): void } | null = null;
  let textTask: { cancel(): void } | null = null;
  let page: PdfPageLike | null = null;

  $effect(() => {
    if (!lazy) {
      near = true;
      return;
    }
    if (!host) return;
    const io = new IntersectionObserver((e) => (near = e.some((x) => x.isIntersecting)), {
      root: root ?? null,
      rootMargin: '600px 0px',
    });
    io.observe(host);
    return () => io.disconnect();
  });

  async function draw() {
    if (!canvas) return;
    const mine = ++token;
    task?.cancel();
    textTask?.cancel();
    busy = true;
    try {
      const p = await doc.getPage(index + 1);
      if (mine !== token || !canvas) return;
      page = p;
      const nat = p.getViewport({ scale: 1 });
      const ratio = Math.max(1, window.devicePixelRatio || 1);
      const offX = -rect.x0 * nat.width * scale;
      const offY = -rect.y0 * nat.height * scale;
      const view = p.getViewport({ scale: scale * ratio, offsetX: offX * ratio, offsetY: offY * ratio });
      canvas.width = Math.max(1, Math.floor(width * ratio));
      canvas.height = Math.max(1, Math.floor(height * ratio));
      const run = p.render({ canvas, viewport: view });
      task = run;
      await run.promise;
      if (mine !== token) return;
      busy = false;
      if (text && layer) await drawText(p, mine, offX, offY);
    } catch (e) {
      // A render that the next one cancelled is not an error.
      if (mine !== token || (e as { name?: string })?.name === 'RenderingCancelledException') return;
      busy = false;
    }
  }

  async function drawText(p: PdfPageLike, mine: number, offX: number, offY: number) {
    const el = layer;
    if (!el) return;
    const { TextLayer } = await import('pdfjs-dist');
    if (mine !== token) return;
    el.replaceChildren();
    // The layer is the whole page, shifted so the trimmed margin falls outside the box.
    el.style.setProperty('--total-scale-factor', String(scale));
    el.style.setProperty('--scale-round-x', '1px');
    el.style.setProperty('--scale-round-y', '1px');
    el.style.left = `${offX}px`;
    el.style.top = `${offY}px`;
    const tl = new TextLayer({
      textContentSource: p.streamTextContent(),
      container: el,
      viewport: p.getViewport({ scale }) as never,
    });
    textTask = tl;
    await tl.render();
    if (mine !== token) return;
    divs = tl.textDivs;
    mark();
  }

  function mark() {
    for (const d of divs) d.classList.remove('hit', 'cur');
    for (const i of hits) divs[i]?.classList.add('hit');
    const c = divs[current];
    if (c && current >= 0) {
      c.classList.add('hit', 'cur');
      // Bring the current hit into view (the scroll layout can have it off screen).
      c.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
    }
  }

  $effect(() => {
    void [doc, index, scale, rect.x0, rect.y0, rect.x1, rect.y1, width, height, text];
    if (near) void draw();
  });
  $effect(() => {
    void [hits, current];
    mark();
  });

  onDestroy(() => {
    token++;
    task?.cancel();
    textTask?.cancel();
    page?.cleanup();
  });
</script>

<div
  bind:this={host}
  class="leaf"
  class:busy
  style:width="{width}px"
  style:height="{height}px"
  data-page={index}
>
  {#if near}
    <canvas bind:this={canvas} style:width="{width}px" style:height="{height}px" style:filter></canvas>
    {#if text}<div bind:this={layer} class="textLayer"></div>{/if}
  {/if}
</div>

<style>
  .leaf {
    position: relative;
    flex: none;
    overflow: hidden;
    background: #fff;
    box-shadow:
      0 1px 3px rgba(0, 0, 0, 0.18),
      0 8px 28px rgba(0, 0, 0, 0.14);
  }
  canvas {
    display: block;
    transition: opacity var(--dur-fast);
  }
  .busy canvas {
    opacity: 0.85;
  }
  .textLayer {
    position: absolute;
    text-align: initial;
    overflow: clip;
    line-height: 1;
    letter-spacing: normal;
    word-spacing: normal;
    transform-origin: 0 0;
    --min-font-size: 1;
    --text-scale-factor: calc(var(--total-scale-factor) * var(--min-font-size));
    --min-font-size-inv: calc(1 / var(--min-font-size));
    -webkit-text-size-adjust: none;
    text-size-adjust: none;
  }
  .textLayer :global(span),
  .textLayer :global(br) {
    color: transparent;
    position: absolute;
    white-space: pre;
    cursor: text;
    transform-origin: 0 0;
    user-select: text;
    -webkit-user-select: text;
  }
  .textLayer > :global(:not(.markedContent)),
  .textLayer :global(.markedContent span:not(.markedContent)) {
    --font-height: 0;
    --scale-x: 1;
    --rotate: 0deg;
    font-size: calc(var(--text-scale-factor) * var(--font-height));
    transform: rotate(var(--rotate)) scaleX(var(--scale-x)) scale(var(--min-font-size-inv));
  }
  .textLayer :global(.markedContent) {
    display: contents;
  }
  .textLayer :global(::selection) {
    background: color-mix(in srgb, var(--color-primary) 45%, transparent);
    color: transparent;
  }
  .textLayer :global(span.hit) {
    background: color-mix(in srgb, var(--color-primary) 45%, transparent);
    border-radius: 2px;
    mix-blend-mode: multiply;
  }
  .textLayer :global(span.cur) {
    background: color-mix(in srgb, var(--color-primary) 80%, transparent);
    outline: 2px solid var(--color-primary);
  }
</style>
