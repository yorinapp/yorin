<script lang="ts">
  import { onMount } from 'svelte';
  import ChevronRight from '@lucide/svelte/icons/chevron-right';
  import type { MangaBalloon } from '../types';
  import { translation } from '../store.svelte';
  import { letterPage, type Lettering } from './letter';
  import PageOverlay from './PageOverlay.svelte';
  import type { MangaTranslation, PageState } from './pages.svelte';
  import type { LetterStyle } from './style';

  /**
   * A sample balloon, original and lettered side by side. The page is drawn here and run through the real lettering
   * (`letterPage`) and the reader's own overlay, so every setting shows exactly as it will on a page.
   */
  let { style }: { style: LetterStyle } = $props();

  const W = 500;
  const H = 200;
  const sample = 'It is lovely weather today.';
  let url = $state('');
  let base = $state<{ balloon: MangaBalloon; letter: Lettering | null } | null>(null);

  const text = $derived(translation.settings?.mangaTextCase === 'normal' ? sample : sample.toUpperCase());
  const mt = {
    active: true,
    show: 'translated',
    get style() {
      return style;
    },
    stateOf: () => st,
  } as unknown as MangaTranslation;

  onMount(async () => {
    const c = document.createElement('canvas');
    c.width = W;
    c.height = H;
    const g = c.getContext('2d')!;
    const bg = g.createLinearGradient(0, 0, W, H);
    bg.addColorStop(0, '#e6dccb');
    bg.addColorStop(1, '#bdb29c');
    g.fillStyle = bg;
    g.fillRect(0, 0, W, H);
    const lines: { x: number; y: number; w: number; h: number }[] = [];
    for (const cx of [128, 372]) {
      g.beginPath();
      g.ellipse(cx, 100, 80, 74, 0, 0, Math.PI * 2);
      g.fillStyle = '#fff';
      g.fill();
      g.lineWidth = 2.5;
      g.strokeStyle = '#111';
      g.stroke();
      g.fillStyle = '#111';
      g.font = '22px "Hiragino Sans", "Noto Sans JP", "Yu Gothic", sans-serif';
      g.textAlign = 'center';
      const rows = ['今日は', 'いい天気', 'ですね'];
      rows.forEach((t, i) => {
        const y = 78 + i * 28;
        g.fillText(t, cx, y + 18);
        if (cx > W / 2) {
          const w = g.measureText(t).width;
          lines.push({ x: (cx - w / 2) / W, y: (y - 2) / H, w: w / W, h: 24 / H });
        }
      });
    }
    url = c.toDataURL('image/png');
    const bmp = await createImageBitmap(c);
    const union = lines.reduce((a, l) => ({
      x: Math.min(a.x, l.x),
      y: Math.min(a.y, l.y),
      w: Math.max(a.x + a.w, l.x + l.w) - Math.min(a.x, l.x),
      h: Math.max(a.y + a.h, l.y + l.h) - Math.min(a.y, l.y),
    }));
    const balloon = {
      id: 1,
      x: union.x,
      y: union.y,
      w: union.w,
      h: union.h,
      cover: union,
      sources: lines,
      vertical: false,
      text: '今日は いい天気 ですね',
      translated: '',
      fontSize: 18,
      lines: [],
      overflow: false,
      rtl: false,
    } as MangaBalloon;
    const letters = await letterPage(bmp, [balloon], true);
    bmp.close();
    base = { balloon, letter: letters[0] ?? null };
  });

  const st = $derived<PageState | null>(
    base
      ? {
          phase: 'done',
          balloons: [{ ...base.balloon, translated: text, bg: '#fff', fg: '#111', letter: base.letter }],
          error: null,
          needs: null,
          height: H,
          width: W,
        }
      : null,
  );
</script>

<div
  class="preview"
  role="img"
  aria-label="Preview of the lettering: the original on the left, the translation on the right"
>
  {#if url}
    <img src={url} alt="" />
    <div class="over"><PageOverlay {mt} src="preview" /></div>
    <span class="arrow"><ChevronRight size={16} strokeWidth={2.6} /></span>
  {/if}
  <span class="cap l">Original</span>
  <span class="cap r">Preview · updates as you change</span>
</div>

<style>
  .preview {
    position: relative;
    aspect-ratio: 5 / 2;
    border-radius: var(--radius-lg);
    overflow: hidden;
    background: #d9cfbd;
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  img,
  .over {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
  }
  .over {
    clip-path: inset(0 0 0 50%);
  }
  .arrow {
    position: absolute;
    left: 50%;
    top: 50%;
    display: grid;
    place-items: center;
    width: 26px;
    height: 26px;
    transform: translate(-50%, -50%);
    border-radius: 50%;
    background: rgb(0 0 0 / 0.55);
    color: #fff;
  }
  .cap {
    position: absolute;
    bottom: 7px;
    font-size: 11px;
    font-weight: 700;
    color: rgb(0 0 0 / 0.62);
  }
  .l {
    left: 12px;
  }
  .r {
    right: 12px;
  }
</style>
