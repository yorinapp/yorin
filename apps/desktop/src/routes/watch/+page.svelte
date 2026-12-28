<script lang="ts">
  import Check from '@lucide/svelte/icons/check';
  import ExternalLink from '@lucide/svelte/icons/external-link';
  import Maximize2 from '@lucide/svelte/icons/maximize-2';
  import PictureInPicture2 from '@lucide/svelte/icons/picture-in-picture-2';
  import SkipForward from '@lucide/svelte/icons/skip-forward';
  import { onMount } from 'svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { keys } from '$lib/keys/scopes.svelte';
  import SourcePicker from '$lib/media/SourcePicker.svelte';
  import StreamList from '$lib/media/StreamList.svelte';
  import EpisodesPanel from '$lib/player/EpisodesPanel.svelte';
  import IntroScreen from '$lib/player/IntroScreen.svelte';
  import PlayerView from '$lib/player/PlayerView.svelte';
  import PlayState from '$lib/player/PlayState.svelte';
  import UpNextCard from '$lib/player/UpNextCard.svelte';
  import { pausedDetails, qualityBadge, type PanelTab } from '$lib/player/chrome';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import { formatTime } from '$lib/player/model.svelte';
  import { isPopout, playback } from '$lib/player/playback.svelte';
  import { skipLabel } from '$lib/player/logic';
  import { isSubtitleFile } from '$lib/player/subtitle-langs';
  import { isTauri } from '$lib/platform';
  import { mediaApi } from '$lib/media';
  import SourceMark from '$lib/media/SourceMark.svelte';
  import { sourceOfChoice, sourceOfProvider } from '$lib/media/watch-source';
  import { qualityLabel } from '$lib/media/streams';
  import { accentStyle } from '$lib/media/format';
  import type { WatchChoices } from '$lib/media/types';

  /**
   * The player for an episode or a movie: `/watch?episode=<id>[&stream=<id>][&category=sub|dub][&t=<seconds>]`. The
   * approved iOS controls (PlayerView) over the window's playback (`playback.svelte.ts`, which keeps the media flow:
   * resume, skips, the watched rule and progress writes, failover, sub/dub, up next, media keys). Leaving with
   * "Mini player" keeps it playing in a corner of the app; "Pop out" moves it into its own always-on-top window
   * (`&popout=1` is that window, whose "Expand" hands it back to the main window).
   */
  const query = page.url.searchParams;
  const p = playback;
  const model = p.model;

  // The logo screen covers the player until the stream's first frame; a failover to another stream (a new session)
  // brings it back. Pausing later never does: it's latched per session.
  let startedSession = $state<string | null>(null);
  $effect(() => {
    if (p.session && model.ticking) startedSession = p.session.sessionId;
  });
  const intro = $derived(
    !p.fatal &&
      (model.phase !== 'error' || p.p2pHolding || p.failingOver) &&
      (!p.session || startedSession !== p.session.sessionId),
  );

  /** The right panel's tab (Episodes, Audio & subs, Sources); null: closed. */
  let panel = $state<PanelTab | null>(null);
  let statsOpen = $state(false);
  /** "Switch source for this show" (anime): loaded when Sources opens. */
  let watch = $state<WatchChoices | null>(null);
  let switching = $state<string | null>(null);
  $effect(() => {
    const id =
      p.session?.mediaId ??
      (page.url.searchParams.get('media') ? Number(page.url.searchParams.get('media')) : null);
    if (id == null) return;
    void mediaApi
      .watchChoices(id)
      .then((w) => (watch = w))
      .catch(() => (watch = null));
  });
  /** The source the stream actually comes from (its provider), else, while one is still found, the title's choice. */
  const playingFrom = $derived.by(() => {
    const s = p.session?.stream;
    if (s) return sourceOfProvider(s.providerId, s.providerName, watch?.choices ?? []);
    const c = watch?.choices.find((x) => x.key === watch?.current);
    return c ? sourceOfChoice(c) : null;
  });

  async function switchSource(key: string) {
    if (switching || key === watch?.current) return;
    switching = key;
    await p.switchSource(key);
    switching = null;
    panel = null;
  }
  /** Leaving for the corner player or the pop-out: the playback outlives this page. */
  let handingOver = false;

  async function close() {
    const href = p.leaveHref();
    await p.stop();
    if (isPopout) {
      if (isTauri) {
        const { commands } = await import('$lib/ipc/bindings');
        await commands.playerPopoutClose(true).catch(() => {});
      }
      return;
    }
    if (history.length > 1) history.back();
    else void goto(href);
  }

  function minimize() {
    handingOver = true;
    p.minimize();
  }

  /** The title in the top bar: its page, with playback carried on in the corner player. */
  function openTitle() {
    handingOver = true;
    p.minimize(true);
  }

  async function popOut() {
    handingOver = true;
    await p.popOut();
  }

  // Where to watch over the player (Play pressed with "Always ask", or the last source had nothing or failed).
  let askOpen = $state(false);
  $effect(() => {
    if (p.ask) askOpen = true;
  });

  function openSources() {
    p.langNotice = null;
    panel = 'sources';
  }

  // The paused screen and the Episodes tab read the playing episode.
  const episode = $derived(p.episodes.find((e) => e.id === p.episodeId) ?? null);
  const details = $derived(
    p.fatal || !p.session
      ? null
      : pausedDetails({ show: p.seriesTitle, movie: p.isMovie, episode, duration: model.duration }),
  );
  const nextEpisode = $derived(
    p.session?.next ? (p.episodes.find((e) => e.id === p.session?.next?.episodeId) ?? null) : null,
  );
  const stream = $derived(p.session?.stream ?? null);
  /** Why nothing plays: the page's dead end, else the engine's error once failover has nothing left. */
  const failure = $derived(
    p.fatal ??
      (model.phase === 'error' && !p.p2pHolding && !p.failingOver
        ? (model.error ?? 'The player stopped.')
        : null),
  );
  /** The top bar's source chip: who serves it and at what quality. */
  const chip = $derived(
    stream && !intro && !failure
      ? {
          name: playingFrom?.name || stream.providerName,
          detail: [qualityLabel(stream), stream.tags.release].filter(Boolean).join(' '),
        }
      : null,
  );
  const failureText = $derived(
    failure
      ? p.sourcesLeft > 0
        ? `${failure} ${p.sourcesLeft} more source${p.sourcesLeft === 1 ? ' is' : 's are'} left for this episode.`
        : failure
      : '',
  );
  const connectDetail = $derived.by(() => {
    const pos = p.sourcePosition;
    const first =
      p.p2pLoading ??
      p.p2pText ??
      (stream ? [qualityLabel(stream), stream.tags.release].filter(Boolean).join(' ') : '');
    return [first, pos && pos.of > 1 ? `source ${pos.n} of ${pos.of}` : null].filter(Boolean).join(' · ');
  });
  function copyDetails() {
    const where = stream ? ` (${stream.providerName}, ${qualityLabel(stream)})` : '';
    void navigator.clipboard?.writeText(`${failure ?? ''}${where}`.trim());
  }

  // A subtitle file dropped on the player loads like "Load subtitle file…" (Tauri gives real paths).
  let dropping = $state(false);
  $effect(() => {
    if (!isTauri) return;
    let off: (() => void) | undefined;
    let gone = false;
    void import('@tauri-apps/api/webview').then(async ({ getCurrentWebview }) => {
      const un = await getCurrentWebview().onDragDropEvent((e) => {
        const d = e.payload;
        if (d.type === 'enter') dropping = d.paths.some(isSubtitleFile);
        else if (d.type === 'leave') dropping = false;
        else if (d.type === 'drop') {
          dropping = false;
          const file = d.paths.find(isSubtitleFile);
          if (file) void p.loadSubtitleFile(file);
        }
      });
      if (gone) un();
      else off = un;
    });
    return () => {
      gone = true;
      off?.();
    };
  });

  $effect(() =>
    keys.push('watch', [
      { combo: 'N', run: () => p.goNext(), label: 'Next episode' },
      { combo: 'S', run: p.skipNow, label: 'Skip opening / ending' },
      ...(isPopout
        ? []
        : [
            { combo: 'M', run: minimize, label: 'Mini player' },
            { combo: 'Shift+Mod+P', run: () => void popOut(), label: 'Pop out the player' },
          ]),
    ]),
  );

  onMount(() => {
    const id = Number(query.get('episode') ?? 0);
    const t = query.get('t');
    if (p.active && p.episodeId === id) {
      // Back from the corner player: the same playback, now full size.
      p.mode = 'full';
    } else {
      void p.start({
        episodeId: id,
        streamId: query.get('stream'),
        category: (query.get('category') as 'sub' | 'dub' | null) ?? null,
        at: t != null && t !== '' ? Number(t) : null,
        engine: query.get('engine'),
        press: (query.get('press') as 'play' | 'ask' | null) ?? null,
        mediaId: query.get('media') ? Number(query.get('media')) : null,
      });
    }
    return () => {
      if (!handingOver && p.mode === 'full') void p.stop();
    };
  });
</script>

<svelte:head><title>{p.seriesTitle || 'Player'} · Yorin</title></svelte:head>

<PlayerView
  {model}
  title={p.seriesTitle || p.intro?.title || ''}
  loading={intro || !!failure}
  subtitle={p.fatal || !p.session || p.isMovie ? '' : (p.session.episodeLabel ?? '')}
  ontitle={isPopout ? undefined : openTitle}
  onclose={close}
  marks={p.marks}
  keepAwake={p.countdown != null}
  bind:panel
  bind:statsOpen
  subtitleTools={p}
  source={chip}
  badge={qualityBadge(stream)}
  hasNext={!p.isMovie && !!p.session?.next}
  onnext={p.goNext}
  variants={p.hasDub && !p.isMovie
    ? { current: p.category ?? 'sub', onpick: (c) => void p.switchCategory(c) }
    : undefined}
  {details}
  accent={p.session ? accentStyle(p.session.kind) : ''}
  episodes={p.isMovie ? undefined : episodesBody}
  sources={sourcesBody}
>
  {#snippet tools()}
    {#if isPopout}
      <button
        class="tool"
        aria-label="Back to the main window"
        use:tooltip={{ text: 'Expand', side: 'bottom', tone: 'dark' }}
        onclick={() => void p.expandFromPopout()}
      >
        <Maximize2 size={17} strokeWidth={2.2} />
      </button>
    {:else if isTauri}
      <button
        class="tool"
        aria-label="Pop out"
        use:tooltip={{ text: 'Pop out', shortcut: 'Shift+Mod+P', side: 'bottom', tone: 'dark' }}
        onclick={() => void popOut()}
      >
        <ExternalLink size={17} strokeWidth={2.2} />
      </button>
    {/if}
  {/snippet}

  {#snippet barTools()}
    {#if !isPopout}
      <button
        class="ctl"
        aria-label="Mini player"
        use:tooltip={{ text: 'Mini player', shortcut: 'M', side: 'top', tone: 'dark' }}
        onclick={minimize}
      >
        <PictureInPicture2 size={21} strokeWidth={2.1} />
      </button>
    {/if}
  {/snippet}

  {#snippet status()}
    {#if p.session && p.p2pText}
      <span
        class="p2pchip tabular"
        class:warn={p.p2pWarn}
        title="Peer-to-peer: downloaded from other people while you watch; your IP address is visible to them"
      >
        {p.p2pText}
      </span>
    {/if}
  {/snippet}

  {#snippet overlay()}
    {#if intro && !p.session}
      <IntroScreen
        title={p.seriesTitle || p.intro?.title || ''}
        logoUrl={p.intro?.logoUrl}
        backdropUrl={p.intro?.backdropUrl}
        status={p.p2pLoading ?? p.p2pText}
      />
    {:else if intro}
      <PlayState
        kind="loading"
        backdropUrl={p.intro?.backdropUrl ?? p.session?.thumbnailUrl}
        provider={playingFrom?.name || stream?.providerName || ''}
        detail={connectDetail}
        canNext={p.sourcesLeft > 0}
        onnext={() => void p.tryNext()}
        onchoose={openSources}
      />
    {:else if failure}
      <PlayState
        kind="error"
        backdropUrl={p.intro?.backdropUrl ?? p.session?.thumbnailUrl}
        reason={failureText}
        canNext={p.sourcesLeft > 0}
        onnext={() => void p.tryNext()}
        onchoose={openSources}
        oncopy={copyDetails}
      />
    {/if}
    {#if p.resumedAt != null}
      <div class="toast left">
        <span>Resumed at {formatTime(p.resumedAt)}</span>
        <button class="btn" onclick={() => void model.seek(0)}>Start over</button>
      </div>
    {:else if p.notice}
      <div class="toast left"><span>{p.notice}</span></div>
    {/if}
    {#if p.langNotice}
      <div class="toast lang" role="status">
        <span>{p.langNotice}</span>
        <button class="btn" onclick={openSources}>Sources</button>
      </div>
    {/if}
    {#if p.countdown != null && p.session?.next}
      <UpNextCard
        label={p.session.next.label}
        tag={nextEpisode ? `E${nextEpisode.number}` : 'Next'}
        imageUrl={nextEpisode?.previewUrl}
        seconds={p.countdown}
        onplay={p.goNext}
        oncancel={p.cancelCountdown}
      />
    {:else if p.pill}
      <button class="pill" onclick={p.skipNow}>
        <SkipForward size={16} strokeWidth={2.2} />
        {skipLabel(p.pill.type)}
        <kbd>S</kbd>
      </button>
    {:else if p.showNext && p.session?.next}
      <button class="pill" onclick={p.goNext}>
        <SkipForward size={16} strokeWidth={2.2} />
        Next episode
        <kbd>N</kbd>
      </button>
    {/if}
  {/snippet}
</PlayerView>

{#snippet episodesBody()}
  <EpisodesPanel
    episodes={p.episodes}
    playingId={p.episodeId}
    paused={model.paused}
    onplay={(id) => {
      panel = null;
      void p.playEpisode(id);
    }}
  />
{/snippet}

{#snippet sourcesBody()}
  <div class="sources">
    {#if p.hasDub && !p.isMovie}
      <div class="seg" role="radiogroup" aria-label="Audio">
        {#each ['sub', 'dub'] as const as c (c)}
          <button
            role="radio"
            aria-checked={(p.category ?? 'sub') === c}
            class:on={(p.category ?? 'sub') === c}
            onclick={() => void p.switchCategory(c)}
          >
            {c === 'sub' ? 'Sub' : 'Dub'}
          </button>
        {/each}
      </div>
    {/if}
    {#if p.session}
      <StreamList
        streams={p.allStreams}
        providers={p.sourceProviders}
        pending={p.sourcesPending}
        onretry={() => p.refreshSources()}
        currentId={p.session.stream.id}
        tone="glass"
        onchoose={(s) => {
          if (s.id === p.session?.stream.id) return;
          panel = null;
          void p.switchStream(s);
        }}
      />
    {/if}
    {#if watch?.choices.length}
      <h3 class="switch-head">Switch source for this show</h3>
      <div class="switch">
        {#each watch.choices as c (c.key)}
          <button
            class="switch-row"
            class:on={c.key === watch.current}
            disabled={switching != null}
            onclick={() => void switchSource(c.key)}
          >
            <SourceMark {...sourceOfChoice(c)} size={18} glass />
            {#if switching === c.key}<span class="hint">
                Switching…
              </span>{:else if c.key === watch.current}<Check size={16} />{/if}
          </button>
        {/each}
      </div>
    {/if}
  </div>
{/snippet}

{#if p.ask}
  <SourcePicker
    bind:open={askOpen}
    mediaId={p.ask.mediaId}
    episodeId={p.episodeId}
    heading={p.intro?.title ? `Where to watch ${p.intro.title}` : 'Where to watch'}
    category={p.category}
    autoplay={p.ask.autoplay}
    note={p.ask.note}
    onchoose={(s) => p.chooseFromSheet(s)}
    ondismiss={() => void close()}
  />
{/if}

{#if dropping}
  <div class="subdrop" aria-hidden="true">
    <div>
      <strong>Drop to load subtitles</strong><span>.srt, .vtt, .ass, .ssa, .sub or a zipped .srt</span>
    </div>
  </div>
{/if}

<style>
  .subdrop {
    position: fixed;
    inset: 0;
    z-index: 50;
    display: grid;
    place-items: center;
    background: rgb(0 0 0 / 0.55);
    pointer-events: none;
  }
  .subdrop div {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    padding: 28px 40px;
    border: 2px dashed rgb(255 255 255 / 0.6);
    border-radius: 22px;
    color: #fff;
    font: 500 13px/1.3 var(--font-sans);
  }
  .subdrop strong {
    font-size: 18px;
  }
  .switch-head {
    margin: 18px 4px 6px;
    font-size: 12px;
    font-weight: 600;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    color: rgb(255 255 255 / 0.55);
  }
  .switch {
    display: grid;
    gap: 2px;
  }
  .switch-row {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 10px 12px;
    border: 0;
    border-radius: 10px;
    background: transparent;
    color: inherit;
    font: inherit;
    text-align: left;
    cursor: pointer;
  }
  .switch-row:hover,
  .switch-row.on {
    background: rgb(255 255 255 / 0.08);
  }
  .switch-row .hint {
    color: rgb(255 255 255 / 0.6);
    font-size: 13px;
  }
  .p2pchip {
    padding: 6px 10px;
    border-radius: 999px;
    background: rgb(28 28 34 / 0.55);
    border: 1px solid rgb(255 255 255 / 0.12);
    color: rgb(255 255 255 / 0.85);
    font: 600 12px/1 var(--font-sans);
    white-space: nowrap;
  }
  .p2pchip.warn {
    color: #ffcc66;
  }
  .toast {
    position: absolute;
    bottom: 110px;
    z-index: 3;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 8px 8px 8px 16px;
    border-radius: 16px;
    background: rgb(20 20 24 / 0.84);
    border: 1px solid rgb(255 255 255 / 0.12);
    color: #fff;
    font: 550 13.5px/1.2 var(--font-sans);
  }
  .toast.left {
    left: 28px;
  }
  .toast.lang {
    top: 84px;
    bottom: auto;
    left: 50%;
    transform: translateX(-50%);
  }
  .toast:not(:has(button)) {
    padding: 10px 16px;
  }
  .btn {
    height: 34px;
    padding: 0 14px;
    border-radius: 17px;
    border: 1px solid rgb(255 255 255 / 0.16);
    background: rgb(255 255 255 / 0.1);
    color: #fff;
    font: 600 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .seg {
    display: flex;
    gap: 4px;
    padding: 4px;
    margin: 0 6px 6px;
    border-radius: 12px;
    background: rgb(255 255 255 / 0.08);
  }
  .seg button {
    flex: 1;
    height: 30px;
    border: 0;
    border-radius: 9px;
    background: transparent;
    color: #fff;
    font: 600 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .seg button.on {
    background: rgb(255 255 255 / 0.9);
    color: #111;
  }
  .sources {
    padding: 0 14px 18px;
  }
  .tool {
    display: grid;
    place-items: center;
    flex: none;
    width: 40px;
    height: 40px;
    padding: 0;
    border-radius: 50%;
    border: 1px solid rgb(255 255 255 / 0.1);
    background: rgb(30 30 34 / 0.62);
    color: #fff;
    cursor: pointer;
  }
  .tool:hover {
    background: rgb(70 70 78 / 0.75);
  }
  .ctl {
    display: flex;
    align-items: center;
    justify-content: center;
    height: 44px;
    min-width: 44px;
    padding: 0 10px;
    box-sizing: border-box;
    border: 0;
    border-radius: 12px;
    background: transparent;
    color: #fff;
    cursor: pointer;
  }
  .ctl:hover {
    background: rgb(255 255 255 / 0.14);
  }
  .tool:focus-visible,
  .ctl:focus-visible,
  .pill:focus-visible,
  .btn:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 2px;
  }
  /* Skip opening / Next episode: a light pill over the bottom right, above the bar, with its key. */
  .pill {
    position: absolute;
    right: calc(var(--panel-space, 0px) + 28px);
    bottom: 120px;
    z-index: 3;
    display: inline-flex;
    align-items: center;
    gap: 10px;
    height: 44px;
    padding: 0 12px 0 18px;
    border-radius: 22px;
    border: 0;
    background: rgb(255 255 255 / 0.94);
    color: #111;
    font: 600 15px/1 var(--font-sans);
    cursor: pointer;
    box-shadow: 0 6px 20px rgb(0 0 0 / 0.35);
  }
  .pill:hover {
    background: #fff;
  }
  .pill kbd {
    display: inline-grid;
    place-items: center;
    min-width: 22px;
    height: 22px;
    border-radius: 6px;
    background: rgb(0 0 0 / 0.1);
    font: 700 12px/1 var(--font-sans);
  }
</style>
