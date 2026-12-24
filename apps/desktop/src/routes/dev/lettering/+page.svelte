<script lang="ts">
  import { onMount } from 'svelte';
  import '$lib/api';
  import PageOverlay from '$lib/translation/manga/PageOverlay.svelte';
  import { MangaTranslation, type Placed } from '$lib/translation/manga/pages.svelte';
  import { fitsAtTarget } from '$lib/translation/manga/blocks';
  import { fontStack } from '$lib/translation/manga/style';
  import { groupLines, letterPage } from '$lib/translation/manga/letter';
  import { captionsPage, oldPage, type SeedPage } from '$lib/translation/manga/testpages';
  import type { MangaBalloon, MangaLine } from '$lib/translation/types';
  import { translation } from '$lib/translation/store.svelte';

  /**
   * Debug page for the manga lettering (browser mock only): draws a synthetic page (`?page=captions` (default) or `?page=old` (colour, gradient, joined and outlined balloons)), reads it as the
   * OCR would (boxes known), groups and letters it with the app's own code and shows the original (left) and the
   * translation over it (right). `?split=1` hands the blocks over as the core's distance grouping makes them (a caption
   * split in pieces); without it they are joined as the core now joins them (lettering item 18).
   */
  const q = new URLSearchParams(typeof location === 'undefined' ? '' : location.search);
  let src = $state('');
  let mt = $state<MangaTranslation | null>(null);
  let status = $state('drawing');
  let ratio = $state('2/3');

  const px = (l: { x: number; y: number; w: number; h: number }, w: number, h: number) => ({
    x: l.x / w,
    y: l.y / h,
    w: l.w / w,
    h: l.h / h,
  });

  /** The translation of a block: its share of the translation of the whole caption (by words of the original). */
  function translate(seed: SeedPage, idx: number[]): string {
    const whole = seed.mergedBlocks.find((m) => m.includes(idx[0]!))!;
    const full = whole.map((i) => seed.lines[i]!.text).join(' ');
    const words = (seed.translations[full] ?? full).split(' ');
    const count = (ix: number[]) =>
      ix
        .map((i) => seed.lines[i]!.text)
        .join(' ')
        .split(' ').length;
    const before = count(whole.filter((i) => i < idx[0]!)) * Number(whole.some((i) => i < idx[0]!));
    const share = (n: number) => Math.round((n / count(whole)) * words.length);
    const from = share(before);
    const to = idx.at(-1) === whole.at(-1) ? words.length : share(before + count(idx));
    return words.slice(from, to).join(' ');
  }

  function balloon(seed: SeedPage, idx: number[], id: number, text: string): MangaBalloon {
    const boxes = idx.map((i) => seed.lines[i]!);
    const x0 = Math.min(...boxes.map((b) => b.x));
    const y0 = Math.min(...boxes.map((b) => b.y));
    const x1 = Math.max(...boxes.map((b) => b.x + b.w));
    const y1 = Math.max(...boxes.map((b) => b.y + b.h));
    const t = px({ x: x0, y: y0, w: x1 - x0, h: y1 - y0 }, seed.width, seed.height);
    const gx = Math.max(t.w * 0.12, 6 / seed.width);
    const gy = Math.max(t.h * 0.06, 6 / seed.height);
    return {
      id,
      x: Math.max(0, t.x - t.w * 0.04),
      y: Math.max(0, t.y - t.h * 0.05),
      w: t.w * 1.08,
      h: t.h * 1.1,
      cover: { x: Math.max(0, t.x - gx), y: Math.max(0, t.y - gy), w: t.w + 2 * gx, h: t.h + 2 * gy },
      sources: boxes.map((b) => px(b, seed.width, seed.height)),
      vertical: false,
      text,
      translated: translate(seed, idx),
      fontSize: 24,
      lines: [],
      overflow: false,
      rtl: false,
    };
  }

  onMount(async () => {
    try {
      await translation.load();
      const seed = q.get('page') === 'old' ? oldPage() : await captionsPage();
      src = seed.url;
      ratio = `${seed.width}/${seed.height}`;
      const bmp = await createImageBitmap(seed.canvas);
      const lines: MangaLine[] = seed.lines.map((l) => ({
        ...px(l, seed.width, seed.height),
        text: l.text,
        confidence: 0.95,
        group: null,
      })) as MangaLine[];
      const grouped = await groupLines(bmp, lines);
      const blocks = q.get('split') ? seed.coreBlocks : seed.mergedBlocks;
      const balloons = blocks.map((idx, k) =>
        balloon(seed, idx, k + 1, idx.map((i) => seed.lines[i]!.text).join(' ')),
      );
      const letters = await letterPage(bmp, balloons, true, grouped, (b) => {
        const ctx = document.createElement('canvas').getContext('2d')!;
        const face = fontStack('');
        const measure = (line: string, size: number) => {
          ctx.font = `700 ${size}px ${face}`;
          return ctx.measureText(line).width;
        };
        return (room, lineHeight) => fitsAtTarget(b.translated ?? '', room, lineHeight, measure);
      });
      const placed: Placed[] = balloons.map((b, i) => ({
        ...b,
        bg: '#fff',
        fg: '#111',
        letter: letters[i] ?? null,
      }));
      const m = new MangaTranslation({
        pages: () => [{ src, key: 'dev' }],
        current: () => [0],
        mode: () => 'manga',
        toast: () => {},
      });
      m.active = true;
      m.pages[src] = {
        phase: 'done',
        balloons: placed,
        error: null,
        needs: null,
        height: seed.height,
        width: seed.width,
      };
      mt = m;
      status = 'ready';
      (window as unknown as { __lettered: unknown }).__lettered = {
        regions: grouped.map((l) => l.region ?? null),
        letters: letters.map(
          (l) => l && { box: l.box, patch: l.patch, narration: l.narration, color: l.color },
        ),
      };
    } catch (e) {
      status = `failed: ${e instanceof Error ? e.stack : String(e)}`;
    }
  });
</script>

<div
  style="display:flex;align-items:flex-start;gap:24px;padding:16px;background:#222;min-height:100vh"
  data-status={status}
>
  {#if src && mt}
    <div style="position:relative;width:560px;aspect-ratio:{ratio}">
      <img {src} alt="original" style="width:100%" />
    </div>
    <div style="position:relative;width:560px;aspect-ratio:{ratio}" data-lettered>
      <img {src} alt="page" style="width:100%" />
      <PageOverlay {mt} {src} />
    </div>
  {:else}
    <pre style="color:#fff;white-space:pre-wrap">{status}</pre>
  {/if}
</div>
