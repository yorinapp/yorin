<script lang="ts">
  import { untrack } from 'svelte';
  import { goto } from '$app/navigation';
  import { api, blockedOf, challengeOf, errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Cover from '$lib/manga/Cover.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { addCopy, openNovel } from './actions';
  import { passCheck as passSiteCheck } from './challenge';
  import type { NovelBook, NovelCopy, NovelCopyPlace } from './api';
  import { authorLine, formatLine } from './opds';
  import { novelsApi } from './index';

  /**
   * A book from the catalogues (Open Library, Google Books, AniList light novels): cover, title, authors, blurb, and
   * "Find a copy": Project Gutenberg, every OPDS server and every installed source are asked for the title, answers
   * fill in as they come, and a copy is added from the place the user picks.
   */
  let { open = $bindable(false), book }: { open?: boolean; book: NovelBook | null } = $props();

  /** `blocked`: the site answered with its own block page, so Try again and the system browser, never a check. */
  type Failure = {
    place: NovelCopyPlace;
    text: string;
    blocked: { host: string; url: string } | null;
    /** A browser check: "Pass the check" opens it at `url`, then the place is asked again. */
    check: { host: string; url: string } | null;
  };
  let phase = $state<'idle' | 'looking' | 'done'>('idle');
  let places = $state<NovelCopyPlace[]>([]);
  let waiting = $state(0);
  let copies = $state<NovelCopy[]>([]);
  let failures = $state<Failure[]>([]);
  let adding = $state<string | null>(null);
  let token = 0;

  const key = (c: NovelCopy) => `${c.kind}:${c.sourceId}:${c.id}`;
  const facts = $derived(
    book
      ? [book.year, book.isbn ? `ISBN ${book.isbn}` : null, book.lightNovel ? 'Light novel' : null]
          .filter(Boolean)
          .join(' · ')
      : '',
  );
  const lookedIn = $derived(
    places
      .filter((p) => !failures.some((f) => f.place.kind === p.kind && f.place.sourceId === p.sourceId))
      .map((p) => p.name)
      .join(', '),
  );

  // A new book, or closing, forgets the search; opening a book starts looking for a copy at once.
  $effect(() => {
    void book;
    if (open && book) {
      if (untrack(() => phase) === 'idle') void untrack(() => find());
    } else if (!open) {
      token++;
      phase = 'idle';
      copies = [];
      failures = [];
      places = [];
      waiting = 0;
    }
  });

  async function find() {
    if (!book) return;
    const t = ++token;
    const wanted = $state.snapshot(book) as NovelBook;
    phase = 'looking';
    copies = [];
    failures = [];
    try {
      places = await novelsApi.copyPlaces();
    } catch (e) {
      phase = 'done';
      failures = [
        {
          place: { kind: 'gutenberg', sourceId: '', name: 'Sources' },
          text: errorText(e),
          blocked: null,
          check: null,
        },
      ];
      return;
    }
    if (t !== token) return;
    waiting = places.length;
    await Promise.all(places.map((place) => look(place, wanted, t)));
    if (t === token) phase = 'done';
  }

  function look(place: NovelCopyPlace, wanted: NovelBook, t: number) {
    return novelsApi
      .findCopy(place, wanted)
      .then((found) => {
        if (t === token) copies = [...copies, ...found];
      })
      .catch((e) => {
        if (t === token)
          failures = [
            ...failures,
            { place, text: errorText(e), blocked: blockedOf(e), check: challengeOf(e) },
          ];
      })
      .finally(() => t === token && waiting--);
  }

  /** Asks one place again, after it refused; the other answers stay. */
  async function retry(f: Failure) {
    if (!book) return;
    const t = token;
    failures = failures.filter((x) => x !== f);
    waiting++;
    phase = 'looking';
    await look(f.place, $state.snapshot(book) as NovelBook, t);
    if (t === token && waiting <= 0) phase = 'done';
  }

  /** The check window at the check's address; when it closes, that place is asked again by itself. */
  async function passCheck(f: Failure) {
    const c = f.check;
    if (!c) return;
    const address = c.url || (c.host ? `https://${c.host}/` : '');
    if (!address) return retry(f);
    try {
      await passSiteCheck(address);
    } catch (e) {
      ui.toast({ title: "Couldn't open the check", detail: errorText(e), tone: 'danger', icon: 'alert' });
    }
    await retry(f);
  }

  async function add(c: NovelCopy) {
    if (!book || adding) return;
    adding = key(c);
    try {
      const n = await addCopy(c, $state.snapshot(book) as NovelBook);
      copies = copies.map((x) => (key(x) === key(c) ? { ...x, inLibrary: true, novelId: n.id } : x));
      ui.toast({
        title: 'Added to your library',
        detail: n.title,
        tone: 'success',
        action: { label: 'Open', run: () => openNovel(n.id) },
      });
    } catch (e) {
      ui.toast({ title: "Couldn't add it", detail: errorText(e), tone: 'danger', icon: 'alert' });
    } finally {
      adding = null;
    }
  }

  function openCopy(c: NovelCopy) {
    if (c.novelId == null) return;
    open = false;
    openNovel(c.novelId);
  }

  const addPlaces = (path: string) => {
    open = false;
    void goto(path);
  };
</script>

<Sheet bind:open label={book?.title ?? 'Book'} width={600}>
  {#if book}
    <div class="book">
      <div class="art"><Cover src={book.coverUrl} title={book.title} kind="novel" /></div>
      <div class="info">
        <h2 class="t-title3">{book.title}</h2>
        {#if book.authors.length}<p class="by">{authorLine(book.authors)}</p>{/if}
        {#if facts}<p class="facts">{facts}</p>{/if}
        <div class="blurb">
          {#if book.description}
            <p>{book.description}</p>
          {:else}
            <p class="none">No description.</p>
          {/if}
        </div>
        <div class="acts">
          <Button
            variant="mode"
            icon="search"
            loading={phase === 'looking' && !copies.length}
            disabled={phase === 'looking'}
            onclick={find}
          >
            {phase === 'idle' ? 'Find a copy' : 'Look again'}
          </Button>
          {#if phase === 'idle'}
            <span class="note">Looks in Project Gutenberg, your servers and your sources.</span>
          {/if}
        </div>
      </div>
    </div>

    {#if phase !== 'idle'}
      <section class="copies" aria-live="polite" aria-label="Copies found">
        {#if phase === 'looking'}
          <p class="state">
            <span class="spin" aria-hidden="true"></span>
            Looking in {waiting} of {places.length}
            {places.length === 1 ? 'place' : 'places'}…
          </p>
        {/if}
        {#each copies as c (key(c))}
          <div class="copy">
            <span class="thumb"><Cover src={c.coverUrl} title={c.title} kind="novel" /></span>
            <span class="what">
              <span class="ct">{c.title}</span>
              <span class="cs">
                {c.sourceName}{c.authors.length ? ` · ${authorLine(c.authors)}` : ''}{c.formats.length
                  ? ` · ${formatLine(c.formats)}`
                  : ''}
              </span>
            </span>
            {#if c.inLibrary && c.novelId != null}
              <span class="have"><Icon name="check" size={14} stroke={2.4} />In library</span>
              <Button size="sm" variant="secondary" icon="book" onclick={() => openCopy(c)}>Open</Button>
            {:else}
              <Button
                size="sm"
                variant="mode"
                icon="download"
                loading={adding === key(c)}
                disabled={!c.canAdd || adding !== null}
                onclick={() => add(c)}
              >
                {c.kind === 'plugin' ? 'Add' : 'Download'}
              </Button>
            {/if}
          </div>
        {/each}
        {#if phase === 'done' && !copies.length}
          <div class="none-found">
            <p>
              No copy of this book in {lookedIn || 'your sources'}.
            </p>
            <p class="t-footnote t-2">Add an OPDS server or a source to look in more places.</p>
            <span class="row">
              <Button size="sm" variant="secondary" onclick={() => addPlaces('/sources?kind=novels')}>
                Sources
              </Button>
              <Button size="sm" variant="secondary" onclick={() => addPlaces('/sources/novel/gutenberg')}>
                Project Gutenberg
              </Button>
            </span>
          </div>
        {/if}
        {#each failures as f (f.place.sourceId + f.place.kind)}
          {#if f.blocked}
            <div class="refused">
              <p class="fail">
                <span class="fi"><Icon name="alert" size={14} /></span>{f.place.name} refused the request
              </p>
              <p class="t-footnote t-2">The site answered with its own block page; no check gets past it.</p>
              <span class="row">
                <Button size="sm" variant="secondary" onclick={() => retry(f)}>Try again</Button>
                {#if f.blocked.url}
                  <Button
                    size="sm"
                    variant="secondary"
                    onclick={() => api.openExternal(f.blocked!.url).catch(() => {})}
                  >
                    Open in browser
                  </Button>
                {/if}
              </span>
            </div>
          {:else if f.check}
            <div class="refused">
              <p class="fail">
                <span class="fi"><Icon name="alert" size={14} /></span>{f.place.name} needs a quick check
              </p>
              <p class="t-footnote t-2">{f.text}</p>
              <span class="row">
                <Button size="sm" variant="secondary" onclick={() => passCheck(f)}>Pass the check</Button>
                <Button size="sm" variant="secondary" onclick={() => retry(f)}>Try again</Button>
              </span>
            </div>
          {:else}
            <p class="fail">
              <span class="fi"><Icon name="alert" size={14} /></span>{f.place.name}: {f.text}
            </p>
          {/if}
        {/each}
      </section>
    {/if}
  {/if}
</Sheet>

<style>
  .book {
    display: grid;
    grid-template-columns: 150px 1fr;
    gap: 22px;
    align-items: start;
  }
  .art {
    border-radius: var(--radius-md);
    overflow: hidden;
    box-shadow: var(--shadow-poster);
  }
  .info {
    display: flex;
    flex-direction: column;
    gap: 6px;
    min-width: 0;
  }
  .by {
    margin: 0;
    font-size: 14px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .facts {
    margin: 0;
    font-size: 12.5px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .blurb {
    margin: 8px 0 4px;
    max-height: 150px;
    overflow: auto;
    font-size: 14px;
    line-height: 1.5;
    color: var(--color-text);
  }
  .blurb p {
    margin: 0;
  }
  .none {
    color: var(--color-text-2);
  }
  .acts {
    display: flex;
    align-items: center;
    gap: 12px;
    margin-top: 6px;
    flex-wrap: wrap;
  }
  .note {
    font-size: 12.5px;
    color: var(--color-text-2);
  }
  .copies {
    display: flex;
    flex-direction: column;
    gap: 8px;
    margin-top: 20px;
    padding-top: 16px;
    border-top: 0.5px solid var(--color-separator);
  }
  .state {
    display: flex;
    align-items: center;
    gap: 10px;
    margin: 0;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .spin {
    flex: none;
    width: 14px;
    height: 14px;
    border-radius: 50%;
    border: 2px solid color-mix(in srgb, var(--mode-accent) 25%, transparent);
    border-top-color: var(--mode-accent);
    animation: spin 0.9s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .copy {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 8px 10px;
    border-radius: var(--radius-md);
    background: var(--color-fill);
  }
  .thumb {
    flex: none;
    width: 36px;
    border-radius: var(--radius-xs, 4px);
    overflow: hidden;
  }
  .what {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 1px;
  }
  .ct {
    font-size: 14px;
    font-weight: 600;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .cs {
    font-size: 12.5px;
    color: var(--color-text-2);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .have {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    font-size: 12.5px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .none-found {
    display: flex;
    flex-direction: column;
    gap: 4px;
    padding: 12px 14px;
    border-radius: var(--radius-md);
    background: var(--color-fill);
  }
  .none-found p {
    margin: 0;
    font-size: 14px;
  }
  .row {
    display: flex;
    gap: 8px;
    margin-top: 8px;
  }
  .fi {
    flex: none;
    display: inline-flex;
    margin-top: 2px;
  }
  .refused {
    display: grid;
    gap: 6px;
  }
  .fail {
    display: flex;
    align-items: flex-start;
    gap: 6px;
    margin: 0;
    font-size: 12.5px;
    color: var(--color-text-2);
  }
</style>
