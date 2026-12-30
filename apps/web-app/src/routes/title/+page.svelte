<script lang="ts">
  import { page } from '$app/state';
  import Button from '$ds/components/Button.svelte';
  import Poster from '$ds/components/Poster.svelte';
  import Segmented from '$ds/components/Segmented.svelte';
  import Skeleton from '$ds/components/Skeleton.svelte';
  import { api, type Episode, type Title } from '$lib/api';
  import { position, pref, resumeAt, setPref, watched } from '$lib/store';

  const RANGE = 100;
  const source = $derived(page.url.searchParams.get('source') ?? '');
  const url = $derived(page.url.searchParams.get('url') ?? '');

  let data = $state<Title | null>(null);
  let error = $state('');
  let range = $state(0);
  let expanded = $state(false);
  let category = $state<'sub' | 'dub'>(pref('category') === 'dub' ? 'dub' : 'sub');

  let run = 0;

  async function load(id: string, target: string, audio: string) {
    const mine = ++run;
    error = '';
    try {
      const found = await api.title(id, target, audio);
      if (mine !== run) return;
      data = found;
      const at = data.episodes.findIndex((e) => !watched(position(id, e.url)));
      range = Math.floor(Math.max(at, 0) / RANGE);
    } catch (e) {
      if (mine === run) error = (e as Error).message;
    }
  }
  // Another title starts empty; switching Sub / Dub keeps the page while the list reloads.
  $effect.pre(() => {
    void [source, url];
    data = null;
  });
  $effect(() => void load(source, url, category));

  const episodes = $derived(data?.episodes ?? []);
  const shown = $derived(episodes.slice(range * RANGE, (range + 1) * RANGE));
  const rich = $derived(shown.some((e) => e.title || e.thumbnail));
  const upNext = $derived(episodes.find((e) => !watched(position(source, e.url))) ?? episodes[0]);
  const meta = $derived(data ? [data.year, data.status, ...data.genres.slice(0, 3)].filter(Boolean) : []);

  const href = (e: Episode) =>
    `/watch?${new URLSearchParams({ source, url, ep: e.url, category })}`;
  const progress = (e: Episode) => {
    const p = position(source, e.url);
    return p && p.length ? Math.min(100, (p.at / p.length) * 100) : 0;
  };
</script>

{#if error}
  <main class="page">
    <p class="error" role="alert">{error}</p>
    <Button onclick={() => load(source, url, category)}>Try again</Button>
  </main>
{:else if !data}
  <main class="page" aria-label="Loading">
    <Skeleton height="320px" radius="var(--radius-xl)" />
  </main>
{:else}
  <header class="hero">
    {#if data.banner ?? data.cover}<img class="backdrop" src={data.banner ?? data.cover} alt="" />{/if}
    <div class="inner">
      <div class="poster"><Poster src={data.cover} title={data.title} kind="anime" /></div>
      <div class="info">
        <span class="kind">Anime · {data.sourceName}</span>
        <h1>{data.title ?? 'Untitled'}</h1>
        {#if meta.length}<p class="tags">{meta.join(' · ')}</p>{/if}
        <div class="actions">
          {#if upNext}
            <a class="play" href={href(upNext)}>
              {resumeAt(position(source, upNext.url)) ? 'Resume' : 'Play'} episode {upNext.number}
            </a>
          {/if}
          {#if data.hasDub}
            <Segmented
              label="Audio"
              size="sm"
              options={[
                { value: 'sub', label: 'Sub' },
                { value: 'dub', label: 'Dub' },
              ]}
              bind:value={category}
              onchange={(v) => setPref('category', v)}
            />
          {/if}
        </div>
      </div>
    </div>
  </header>

  <main class="page">
    {#if data.description}
      <p class="desc" class:clamp-3={!expanded}>{data.description}</p>
      <button type="button" class="link" onclick={() => (expanded = !expanded)}>
        {expanded ? 'Less' : 'More'}
      </button>
    {/if}

    <h2 class="t-title3">{episodes.length} {episodes.length === 1 ? 'episode' : 'episodes'}</h2>
    {#if episodes.length > RANGE}
      <div class="ranges">
        {#each { length: Math.ceil(episodes.length / RANGE) } as _, i (i)}
          <button type="button" class:on={i === range} onclick={() => (range = i)}>
            {episodes[i * RANGE]?.number}–{episodes[Math.min((i + 1) * RANGE, episodes.length) - 1]?.number}
          </button>
        {/each}
      </div>
    {/if}

    {#if rich}
      <div class="list">
        {#each shown as e (e.url)}
          <a class="ep" class:seen={watched(position(source, e.url))} href={href(e)}>
            <div class="still">
              <Poster src={e.thumbnail ?? data.cover} title={data.title} kind="anime" ratio="16 / 9" icon />
              <span class="line" style:width="{progress(e)}%"></span>
            </div>
            <span class="text">
              <span class="n">Episode {e.number}{e.filler ? ' · Filler' : ''}</span>
              {#if e.title}<span class="t clamp-2">{e.title}</span>{/if}
            </span>
          </a>
        {/each}
      </div>
    {:else}
      <div class="tiles">
        {#each shown as e (e.url)}
          <a class="tile tabular" class:seen={watched(position(source, e.url))} href={href(e)}>
            {e.number}
            <span class="line" style:width="{progress(e)}%"></span>
          </a>
        {/each}
      </div>
    {/if}
  </main>
{/if}

<style>
  .hero {
    position: relative;
    isolation: isolate;
    overflow: hidden;
    background: #0b0a1c;
    /* Over art everything is light, whatever the theme. */
    --color-text: #fff;
    --color-text-2: rgb(255 255 255 / 0.8);
    --color-text-3: rgb(255 255 255 / 0.6);
    --color-fill: rgb(255 255 255 / 0.14);
    --color-fill-2: rgb(255 255 255 / 0.22);
    --color-hairline: rgb(255 255 255 / 0.14);
    --color-elevated: rgb(255 255 255 / 0.28);
    --color-card: rgb(255 255 255 / 0.28);
    --seg-accent: #0b0a1c;
    color: var(--color-text);
  }
  .backdrop {
    position: absolute;
    inset: 0;
    z-index: -2;
    width: 100%;
    height: 100%;
    object-fit: cover;
    object-position: center 22%;
    filter: blur(14px);
    transform: scale(1.08);
    opacity: 0.55;
  }
  .hero::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: -1;
    background: linear-gradient(0deg, rgb(11 10 28 / 0.9), rgb(11 10 28 / 0.25));
  }
  .inner {
    display: grid;
    grid-template-columns: clamp(110px, 24vw, 200px) minmax(0, 1fr);
    gap: clamp(14px, 3vw, 36px);
    align-items: end;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
    padding: var(--space-9) var(--page-x) var(--space-6);
  }
  .poster {
    border-radius: var(--radius-lg);
    --art-radius: var(--radius-lg);
    overflow: hidden;
    box-shadow: 0 30px 60px -20px rgb(0 0 0 / 0.8);
  }
  .info {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 10px;
    min-width: 0;
  }
  .kind {
    font-size: 12px;
    font-weight: 800;
    letter-spacing: 0.14em;
    text-transform: uppercase;
    color: var(--mode-accent);
  }
  h1 {
    font-size: clamp(24px, 4vw, 52px);
    font-weight: 900;
    line-height: 1.02;
    letter-spacing: -0.025em;
    overflow-wrap: anywhere;
  }
  .tags {
    color: rgb(255 255 255 / 0.8);
    font-size: var(--text-footnote);
  }
  .actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: var(--space-3);
  }
  .play {
    padding: 12px 22px;
    border-radius: var(--radius-pill);
    background: var(--mode-accent);
    color: var(--mode-on);
    font-weight: 700;
    box-shadow: var(--glow);
  }
  .desc {
    max-width: 80ch;
    color: var(--color-text-2);
    white-space: pre-line;
  }
  .link {
    padding: 4px 0;
    border: none;
    background: none;
    color: var(--mode-accent);
    font-weight: 600;
    font-size: var(--text-footnote);
  }
  h2 {
    margin: var(--space-6) 0 var(--space-3);
  }
  .ranges {
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-2);
    margin-bottom: var(--space-4);
  }
  .ranges button {
    padding: 6px 12px;
    border: none;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    font-size: var(--text-footnote);
  }
  .ranges button.on {
    background: var(--mode-accent);
    color: var(--mode-on);
  }
  .tiles {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(56px, 1fr));
    gap: var(--space-2);
  }
  .tile {
    position: relative;
    display: grid;
    place-items: center;
    height: 48px;
    overflow: hidden;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    font-weight: 650;
  }
  .tile:hover {
    background: var(--color-fill-2);
  }
  .list {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(min(360px, 100%), 1fr));
    gap: var(--space-3);
  }
  .ep {
    display: grid;
    grid-template-columns: 136px minmax(0, 1fr);
    gap: var(--space-3);
    align-items: center;
    padding: var(--space-2);
    border-radius: var(--radius-md);
    background: var(--color-card);
  }
  .still {
    position: relative;
    overflow: hidden;
    border-radius: var(--radius-sm);
  }
  .text {
    display: flex;
    flex-direction: column;
    gap: 2px;
    min-width: 0;
  }
  .n {
    font-weight: 650;
    font-size: var(--text-footnote);
  }
  .t {
    color: var(--color-text-2);
    font-size: var(--text-footnote);
  }
  .seen {
    opacity: 0.55;
  }
  .line {
    position: absolute;
    left: 0;
    bottom: 0;
    height: 3px;
    background: var(--mode-accent);
  }
</style>
