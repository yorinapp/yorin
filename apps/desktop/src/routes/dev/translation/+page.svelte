<script lang="ts">
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import { commands } from '$lib/ipc/bindings';
  import { isTauri } from '$lib/platform';
  import { translationApi } from '$lib/translation';
  import { SubtitleTranslation } from '$lib/translation/subtitles.svelte';
  import '$lib/api';
  import { getReaderSource } from '$lib/reader/source';
  import { BookTranslation } from '$lib/translation/books.svelte';
  import { MangaTranslation } from '$lib/translation/manga/pages.svelte';
  import { novelsApi } from '$lib/novels';
  import { translation } from '$lib/translation/store.svelte';

  /**
   * Scripted checks of the translation paths inside the real app (debug builds): the subtitle job over IPC and the
   * loopback proxy, the Bergamot download and the device bridge, the Tesseract data download and its `yorin://` route.
   * the steps come from `static/__tr-steps.json` (`{"id":"n","steps":["subtitle","device","ocr","book","manga"]}`, untracked, `srt` from the URL query) and each and logs `[tr-test] <step> PASS|FAIL <detail>` to the
   * terminal (`dev_log`). Nothing here ships in a release: the route is only reached with the dev flag.
   */
  let lines = $state<string[]>([]);
  const log = async (m: string) => {
    lines.push(m);
    if (isTauri) await commands.devLog(`[tr-test] ${m}`);
  };
  const q = (k: string) => new URLSearchParams(location.search).get(k) ?? '';

  async function step(name: string, fn: () => Promise<string>) {
    const t = performance.now();
    try {
      await log(`${name} PASS ${await fn()} (${Math.round(performance.now() - t)} ms)`);
    } catch (e) {
      await log(`${name} FAIL ${e instanceof Error ? e.message : JSON.stringify(e)}`);
    }
  }

  async function subtitle() {
    await translation.load();
    await translation.save({ mode: 'online', source: 'auto', target: 'en' });
    const sessionId = await invoke<string>('translation_dev_session');
    const applied: { url: string; label: string; how: string }[] = [];
    const job = new SubtitleTranslation({
      sessionId: () => sessionId,
      position: () => 0,
      apply: async (o, how) => void applied.push({ url: o.url, label: o.label, how: JSON.stringify(how) }),
      toast: () => {},
    });
    await job.start({
      source: 'auto',
      target: 'en',
      candidate: { id: 'x', label: 'Japanese', lang: 'ja', url: q('srt'), name: 'test.srt' },
    });
    const t0 = Date.now();
    while (job.phase === 'running' && Date.now() - t0 < 90000) await new Promise((r) => setTimeout(r, 200));
    if (job.phase !== 'done') throw new Error(`phase ${job.phase} ${JSON.stringify(job.error)}`);
    const last = applied.at(-1);
    if (!last || applied.length < 2) throw new Error(`apply calls: ${JSON.stringify(applied)}`);
    const text = await (await fetch(last.url)).text();
    if (!/last night|good morning|stars/i.test(text))
      throw new Error(`not translated: ${text.slice(0, 200)}`);
    return `${applied.length} apply calls (${applied.map((a) => a.how).join(' ')}), label "${last.label}", served ${text.length} bytes: ${JSON.stringify(text.slice(0, 160))}`;
  }

  async function device() {
    await translation.load();
    const pairs = await translationApi.devicePairs(true);
    const ja = pairs.find((p) => p.from === 'ja' && p.to === 'en');
    if (!ja) throw new Error(`no ja>en pair among ${pairs.length}`);
    if (!ja.installed) await translationApi.deviceDownload('ja', 'en');
    await translation.save({ mode: 'device', source: 'ja', target: 'en' });
    const out = await translationApi.translate({
      texts: ['昨日の夜、星が湖に落ちた。', '彼女は何も言わなかった。'],
      kind: 'subtitles',
      format: 'plain',
      source: 'ja',
      target: 'en',
    });
    if (out.error) throw new Error(JSON.stringify(out.error));
    if (!/last night/i.test(out.results[0] ?? '')) throw new Error(JSON.stringify(out.results));
    return JSON.stringify(out.results);
  }

  async function ocr() {
    const sets = await translationApi.ocrSets();
    const ja = sets.find((s) => s.id === 'ja');
    if (!ja) throw new Error('no ja set');
    if (!ja.installed) await translationApi.ocrDownload('ja');
    const base = /windows/i.test(navigator.userAgent) ? 'http://yorin.localhost/' : 'yorin://localhost/';
    const out: string[] = [];
    const tryFetch = async (label: string, url: string, init?: RequestInit) => {
      try {
        const r = await fetch(url, init);
        const n = (await r.arrayBuffer()).byteLength;
        out.push(`${label}: ${r.status} ${n}B`);
      } catch (e) {
        out.push(`${label}: ${e instanceof Error ? e.message : e}`);
      }
    };
    await tryFetch('fetch tessdata', `${base}tessdata/jpn_vert.traineddata`);
    await tryFetch('fetch tessdata cors', `${base}tessdata/eng.traineddata`, { mode: 'cors' });
    await tryFetch('fetch cover', `${base}cover/1`);
    const xhr = await new Promise<string>((res) => {
      const x = new XMLHttpRequest();
      x.open('GET', `${base}tessdata/eng.traineddata`);
      x.responseType = 'arraybuffer';
      x.onload = () => res(`${x.status} ${(x.response as ArrayBuffer).byteLength}B`);
      x.onerror = () => res('error');
      x.send();
    });
    out.push(`xhr tessdata: ${xhr}`);
    const img = await new Promise<string>((res) => {
      const i = new Image();
      i.onload = () => res('loaded');
      i.onerror = () => res('error');
      i.src = `${base}cover/1`;
    });
    out.push(`img cover: ${img}`);
    return out.join(' | ');
  }

  const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

  async function book() {
    await translation.load();
    await translation.save({ mode: 'online', source: 'auto', target: 'en' });
    const o = await novelsApi.chapterOpen(1);
    const shown: (string | null)[] = [];
    const b = new BookTranslation({ show: (h) => void shown.push(h), toast: () => {} });
    await b.start({ chapterKey: 'dev-book-1', html: o.html, progression: () => 0 });
    const t0 = Date.now();
    while (b.phase !== 'done' && b.phase !== 'failed' && Date.now() - t0 < 90000) await wait(300);
    const last = shown.at(-1) ?? '';
    const plain = last.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ');
    if (b.phase === 'failed' || !/lighthouse|stars|tide/i.test(plain))
      throw new Error(`phase ${b.phase}: ${plain.slice(0, 300)}`);
    await b.setView('both');
    return `phase ${b.phase}, ${b.done}/${b.total}, ${shown.length} renders, html ${last.length} bytes: ${JSON.stringify(plain.slice(0, 260))}`;
  }

  async function manga() {
    await translation.load();
    await translation.save({ mode: 'online', source: 'ja', target: 'en' });
    const src = getReaderSource();
    const open = await src.open('1', '1');
    const pages = open.pages.map((p) => ({ src: p.src, key: `dev-manga-${p.index}` }));
    const m = new MangaTranslation({
      pages: () => pages,
      current: () => [0],
      mode: () => 'manga',
      toast: () => {},
    });
    await m.refreshSets();
    await m.start();
    const t0 = Date.now();
    const first = pages[0]!.src;
    while (Date.now() - t0 < 120000) {
      const st = m.stateOf(first);
      if (st && (st.phase === 'done' || st.phase === 'failed' || st.phase === 'needsData')) break;
      await wait(500);
    }
    const st = m.stateOf(first);
    if (!st || st.phase !== 'done')
      throw new Error(`phase ${st?.phase} ${JSON.stringify(st?.error)} ${JSON.stringify(st?.needs)}`);
    return `${pages.length} pages, first src ${first.slice(0, 40)}, ${st.balloons.length} balloons: ${JSON.stringify(st.balloons.map((x) => [x.text, x.translated]).slice(0, 6))}`;
  }

  let ran = '';
  async function poll() {
    for (;;) {
      try {
        const j = await (await fetch(`/__tr-steps.json?${Date.now()}`)).json();
        if (j.id && j.id !== ran) {
          ran = j.id;
          for (const s of j.steps as string[]) {
            if (s === 'subtitle') await step('subtitle', subtitle);
            if (s === 'device') await step('device', device);
            if (s === 'ocr') await step('ocr', ocr);
            if (s === 'book') await step('book', book);
            if (s === 'manga') await step('manga', manga);
          }
          await log(`batch ${j.id} done`);
        }
      } catch {
        /* no file */
      }
      await wait(2000);
    }
  }
  onMount(() => void poll());
</script>

<pre style="padding:24px;font:13px/1.5 monospace;white-space:pre-wrap">{lines.join('\n')}</pre>
