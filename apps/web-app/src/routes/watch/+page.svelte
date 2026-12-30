<script lang="ts">
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import Button from '$ds/components/Button.svelte';
  import { api, type Episode, type Stream, type Title } from '$lib/api';
  import Player from '$lib/Player.svelte';
  import { pref, setPref } from '$lib/store';

  const params = $derived(page.url.searchParams);
  const source = $derived(params.get('source') ?? '');
  const url = $derived(params.get('url') ?? '');
  const ep = $derived(params.get('ep') ?? '');
  const category = $derived(params.get('category') ?? undefined);

  let title = $state<Title | null>(null);
  let streams = $state<Stream[] | null>(null);
  let chosen = $state(0);
  let error = $state('');
  let run = 0;

  async function load(id: string, episode: string, kind?: string) {
    const mine = ++run;
    streams = null;
    error = '';
    try {
      const found = (await api.streams(id, episode, kind)).streams;
      if (mine !== run) return;
      // The quality and server picked last, when this episode has it too.
      const last = pref(`stream:${id}`);
      chosen = Math.max(
        0,
        found.findIndex((s) => name(s) === last),
      );
      streams = found;
    } catch (e) {
      if (mine === run) error = (e as Error).message;
    }
  }
  $effect(() => void load(source, ep, category));
  $effect(() => {
    api
      .title(source, url, category)
      .then((t) => (title = t))
      .catch(() => (title = null));
  });

  const name = (s: Stream) =>
    [s.quality, s.label, s.kind === 'unknown' ? null : s.kind].filter(Boolean).join(' · ') ||
    `Stream ${s.id + 1}`;

  const index = $derived(title?.episodes.findIndex((e) => e.url === ep) ?? -1);
  const current = $derived(title?.episodes[index]);
  const previous = $derived(index > 0 ? title?.episodes[index - 1] : undefined);
  const next = $derived(index >= 0 ? title?.episodes[index + 1] : undefined);

  function open(e: Episode) {
    const q = new URLSearchParams({ source, url, ep: e.url, ...(category ? { category } : {}) });
    void goto(`/watch?${q}`);
  }
  function pick(i: number) {
    chosen = i;
    const s = streams?.[i];
    if (s) setPref(`stream:${source}`, name(s));
  }
  /** A stream that fails moves on to the next one. */
  function failed() {
    if (streams && chosen + 1 < streams.length) chosen += 1;
    else error = 'None of the streams for this episode would play.';
  }
</script>

<svelte:head><title>{title?.title ?? 'Watch'} · Yorin Web</title></svelte:head>

<main class="watch">
  <div class="stage">
    {#if streams?.[chosen]}
      {#key `${ep}|${chosen}`}
        <Player
          stream={streams[chosen]!}
          {source}
          episode={ep}
          onfail={failed}
          onnext={next ? () => open(next) : undefined}
        />
      {/key}
    {:else}
      <div class="wait">
        {#if error}{error}{:else if streams}No stream of this episode can play in a browser.{:else}Finding
          streams…{/if}
      </div>
    {/if}
  </div>

  <div class="page">
    <a class="back" href="/title?{new URLSearchParams({ source, url })}">{title?.title ?? 'Back to the title'}</a>
    <h1 class="t-title3">
      {current ? `Episode ${current.number}${current.title ? ` · ${current.title}` : ''}` : 'Episode'}
    </h1>
    {#if error && streams}<p class="error" role="alert">{error}</p>{/if}
    <div class="controls">
      <Button icon="back" disabled={!previous} onclick={() => previous && open(previous)}>Previous</Button>
      <Button trailingIcon="forward" disabled={!next} onclick={() => next && open(next)}>Next</Button>
      {#if streams && streams.length}
        <label>
          Stream
          <select value={chosen} onchange={(e) => pick(Number(e.currentTarget.value))}>
            {#each streams as s, i (s.id)}<option value={i}>{name(s)}</option>{/each}
          </select>
        </label>
      {/if}
      {#if error}<Button onclick={() => load(source, ep, category)}>Try again</Button>{/if}
    </div>
    <p class="t-caption t-3">Space play/pause · ← → 10 seconds · ↑ ↓ volume · F full screen · M mute</p>
  </div>
</main>

<style>
  .stage {
    background: #000;
    aspect-ratio: 16 / 9;
    max-height: calc(100dvh - var(--layout-titlebar) - 60px);
    width: 100%;
  }
  .wait {
    display: grid;
    place-items: center;
    height: 100%;
    padding: var(--space-4);
    text-align: center;
    color: rgb(255 255 255 / 0.8);
  }
  .back {
    color: var(--mode-accent);
    font-weight: 700;
    font-size: var(--text-footnote);
  }
  .controls {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: var(--space-3);
    margin: var(--space-3) 0 var(--space-4);
  }
  label {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    font-size: var(--text-footnote);
    color: var(--color-text-2);
  }
  select {
    max-width: 60vw;
    padding: 8px 10px;
    border: 1px solid var(--color-hairline);
    border-radius: var(--radius-sm);
    background: var(--color-card);
    color: var(--color-text);
  }
</style>
