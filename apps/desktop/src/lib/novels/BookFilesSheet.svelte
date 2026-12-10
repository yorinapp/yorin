<script lang="ts">
  import { passCheck, silentCheck } from './challenge';
  import { createDownloadFlow, phaseText, STEP_TEXT, type DownloadFlow, type FlowStep } from './downloadFlow';
  import { onMount, untrack } from 'svelte';
  import { api, challengeOf, errorText } from '$lib/api';
  import Badge from '$lib/ds/components/Badge.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { openNovel } from './actions';
  import type { Novel, NovelBookFile, NovelBookFileDownloaded, NovelBookFileProgress } from './api';
  import { fileSize } from './format';
  import { novelsApi } from './index';
  import { novelStore } from './store.svelte';

  /**
   * "Download book": the whole-book files (any format) a plugin offers for a novel. Picking one downloads it in the
   * core with progress and a cancel button, then it becomes its own book in the library, ready to open. When the
   * novel had no chapters of its own, the book took its place: `onreplaced` gets it (the page opens it in its place).
   */
  let {
    open = $bindable(false),
    novel,
    readAfter = false,
    onreplaced,
  }: {
    open?: boolean;
    novel: Novel;
    readAfter?: boolean;
    onreplaced?: (book: Novel) => void;
  } = $props();

  type Failure = { text: string; challenge: { host: string; url: string } | null };

  let files = $state<NovelBookFile[] | null>(null);
  let loadError = $state<Failure | null>(null);
  let active = $state<string | null>(null);
  let progress = $state<NovelBookFileProgress | null>(null);
  /** What the attempt waits for while the core has nothing to report (a check, a restart). */
  let step = $state<FlowStep>('running');
  let flow: DownloadFlow<NovelBookFileDownloaded> | null = null;
  let failed = $state<Record<string, string>>({});
  let done = $state<Record<string, Novel>>({});

  // Each load gets a number; a reply for an older load (or after the sheet closed) is dropped.
  let loadSeq = 0;
  async function load() {
    const seq = ++loadSeq;
    const id = novel.id;
    files = null;
    loadError = null;
    try {
      const got = await novelsApi.bookFiles(id);
      if (seq === loadSeq && open) {
        files = got;
        // "Download & read" with a single file: start it right away.
        const only = got.length === 1 ? got[0] : undefined;
        if (readAfter && only) void download(only);
      }
    } catch (e) {
      if (seq === loadSeq && open) loadError = { text: errorText(e), challenge: challengeOf(e) };
    }
  }

  // Load once each time the sheet opens. Only `open` is tracked: the novel object is refreshed while the sheet is
  // up (library changes), and re-running then restarted the request over and over (the sheet flickered).
  $effect(() => {
    if (open) untrack(() => void load());
    else loadSeq++;
  });

  onMount(() => {
    let off: (() => void) | undefined;
    void novelsApi
      .onBookFileProgress((p) => {
        if (p.novelId === novel.id && p.url === active) {
          progress = p;
          step = 'running';
        }
      })
      .then((u) => (off = u));
    return () => off?.();
  });

  async function solve() {
    if (!loadError?.challenge) return;
    try {
      if (await passCheck(loadError.challenge.url)) void load();
    } catch (e) {
      loadError = { text: errorText(e), challenge: null };
    }
  }

  /**
   * One user attempt: the row stays busy from the press to the book or its own failure. A browser check ends the
   * core's run, but not the attempt: the check is confirmed (hidden, else the window at the address that showed it)
   * and the same download restarts (see `downloadFlow.ts`). It never falls back to the list.
   */
  async function download(f: NovelBookFile) {
    if (active) return;
    active = f.url;
    progress = null;
    step = 'running';
    const { [f.url]: _, ...rest } = failed;
    failed = rest;
    const attempt = createDownloadFlow<NovelBookFileDownloaded>({
      run: () => novelsApi.bookFileDownload(novel.id, f.url),
      hiddenCheck: (url) => silentCheck(url),
      visibleCheck: (url) => api.openChallenge(url).catch(() => false),
      describe: (e) => ({
        text: errorText(e),
        challenge: challengeOf(e),
        cancelled: errorText(e).startsWith('Download cancelled'),
      }),
      onStep: (s) => {
        step = s;
        progress = null;
      },
      trace: (event, ok) => void novelsApi.trace(event, ok).catch(() => {}),
    });
    flow = attempt;
    try {
      const out = await attempt.run();
      if (out.kind === 'done') {
        const book = out.value.book;
        done = { ...done, [f.url]: book };
        void novelStore.load();
        if (out.value.replaced && onreplaced) {
          // The novel left the library for the book: its page gives way to the book's.
          open = false;
          onreplaced(book);
        } else if (readAfter) {
          // The book's own page opens: EPUB and PDF read from there, any other format opens in another app.
          openBook(book);
        }
      } else if (out.kind === 'failed') {
        failed = {
          ...failed,
          [f.url]: out.challenge
            ? `${out.text}. The site still asks for a check: Retry opens it again.`
            : out.text,
        };
      }
    } finally {
      active = null;
      progress = null;
      flow = null;
    }
  }

  function cancel(f: NovelBookFile) {
    flow?.cancel();
    void novelsApi.bookFileCancel(novel.id, f.url);
  }

  function openBook(b: Novel) {
    open = false;
    openNovel(b.id);
  }

  const fraction = (p: NovelBookFileProgress | null) =>
    p && p.total ? Math.min(1, p.received / p.total) : null;
  const bytes = (n: number) => fileSize(Math.round(n));
</script>

<Sheet bind:open label="Download book" width={520}>
  <div class="c">
    <h2 class="t-title3">Download book</h2>
    <p class="t-2 t-footnote">
      The source offers {novel.title} as a file. It is added to your library as its own book.
    </p>
    {#if loadError}
      <div class="notice" role="alert">
        <Icon name={loadError.challenge ? 'shield' : 'alert'} size={18} />
        <span>{loadError.text}</span>
        {#if loadError.challenge}
          <Button size="sm" onclick={() => void solve()}>Open check</Button>
        {:else}
          <Button size="sm" variant="secondary" onclick={() => void load()}>Try again</Button>
        {/if}
      </div>
    {:else if !files}
      <div class="list" aria-busy="true">
        {#each [0, 1, 2] as i (i)}
          <div class="row"><Skeleton height="16px" width="60%" /></div>
        {/each}
      </div>
    {:else if files.length === 0}
      <EmptyState icon="book" title="No files" message="This source has no book files for this novel." />
    {:else}
      <ul class="list">
        {#each files as f (f.url)}
          {@const book = done[f.url]}
          <li class="row" class:busy={active === f.url}>
            <span class="fmt">
              <Badge tone="neutral">
                {f.format ? f.format.toUpperCase() : 'File'}
              </Badge>
            </span>
            <div class="meta">
              <span class="name">{f.name}</span>
              {#if active === f.url}
                <ProgressBar value={fraction(progress) ?? 0} label="Downloading {f.name}" />
                <span class="sub tabular" role="status" aria-live="polite">
                  {#if step !== 'running'}
                    {STEP_TEXT[step]}
                  {:else if progress && (progress.phase ?? 'downloading') !== 'downloading'}
                    {phaseText(progress)}
                  {:else if progress && progress.total}
                    {bytes(progress.received)} of {bytes(progress.total)}
                  {:else if progress}
                    {bytes(progress.received)}
                  {:else}
                    Starting
                  {/if}
                </span>
              {:else if failed[f.url]}
                <span class="sub bad">{failed[f.url]}</span>
              {:else if f.size != null}
                <span class="sub tabular">{fileSize(f.size)}</span>
              {/if}
            </div>
            {#if active === f.url}
              <Button size="sm" variant="secondary" onclick={() => cancel(f)}>Cancel</Button>
            {:else if book}
              <Button size="sm" onclick={() => openBook(book)}>Open</Button>
            {:else}
              <Button
                size="sm"
                variant="secondary"
                icon="download"
                disabled={active !== null}
                onclick={() => void download(f)}
              >
                {failed[f.url] ? 'Retry' : 'Download'}
              </Button>
            {/if}
          </li>
        {/each}
      </ul>
    {/if}
    <div class="end"><Button variant="ghost" onclick={() => (open = false)}>Close</Button></div>
  </div>
</Sheet>

<style>
  .c {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .list {
    list-style: none;
    margin: 6px 0 0;
    padding: 0;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    max-height: 380px;
    overflow-y: auto;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 56px;
    padding: 8px 12px;
    border-bottom: 0.5px solid var(--color-separator);
  }
  .row:last-child {
    border-bottom: none;
  }
  .fmt {
    width: 56px;
    flex: none;
  }
  .meta {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 4px;
  }
  .name {
    font-size: 14px;
    font-weight: 500;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .sub {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .sub.bad {
    color: var(--color-danger);
  }
  .notice {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 12px;
    border-radius: var(--radius-lg);
    background: var(--color-fill);
    font-size: 13.5px;
  }
  .notice span {
    flex: 1;
  }
  .end {
    display: flex;
    justify-content: flex-end;
    margin-top: 6px;
  }
</style>
