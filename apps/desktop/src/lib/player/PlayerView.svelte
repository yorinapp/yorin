<script lang="ts">
  import Captions from '@lucide/svelte/icons/captions';
  import ChevronLeft from '@lucide/svelte/icons/chevron-left';
  import Ellipsis from '@lucide/svelte/icons/ellipsis';
  import Layers from '@lucide/svelte/icons/layers';
  import List from '@lucide/svelte/icons/list';
  import Maximize from '@lucide/svelte/icons/maximize';
  import Minimize from '@lucide/svelte/icons/minimize';
  import Pause from '@lucide/svelte/icons/pause';
  import Play from '@lucide/svelte/icons/play';
  import RotateCcw from '@lucide/svelte/icons/rotate-ccw';
  import RotateCw from '@lucide/svelte/icons/rotate-cw';
  import SkipForward from '@lucide/svelte/icons/skip-forward';
  import Volume2 from '@lucide/svelte/icons/volume-2';
  import VolumeX from '@lucide/svelte/icons/volume-x';
  import type { Snippet } from 'svelte';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import { keys } from '$lib/keys/scopes.svelte';
  import { isMac, isTauri } from '$lib/platform';
  import { settings } from '$lib/settings/settings.svelte';
  import { SPEEDS, seekNotice, speedText, stepSpeed, togglePanel, type PanelTab } from './chrome';
  import KeyNotice from './KeyNotice.svelte';
  import { audioOutputs } from './output.svelte';
  import { outputIcons } from './output-icons';
  import PlayerMenu, { type MenuItem } from './PlayerMenu.svelte';
  import PlayerPanel from './PlayerPanel.svelte';
  import SeekBar from './SeekBar.svelte';
  import ShortcutsSheet from './ShortcutsSheet.svelte';
  import SubtitleOverlay from './SubtitleOverlay.svelte';
  import TracksPanel from './TracksPanel.svelte';
  import SubtitleBanner from '$lib/translation/SubtitleBanner.svelte';
  import TranslatePopover from '$lib/translation/TranslatePopover.svelte';
  import type { SubtitleTools } from './subtitle-tools';
  import type { PlayerModel } from './model.svelte';

  /**
   * The player chrome (docs/design/player-desktop): a top bar (back, title and "S1 · E2 · name", the source chip),
   * one bottom bar (transport and volume on the left; Episodes, Sources, Audio & subs, speed, More, Mini player and
   * Full screen on the right) under the seek bar, and ONE right panel (Episodes | Audio & subs | Sources) that the
   * bars make room for. Paused dims the video and says what you are watching. It draws nothing behind the video: with
   * mpv the page is transparent and the frames come from the native layer underneath.
   */
  let {
    model,
    title,
    subtitle = '',
    ontitle,
    onclose,
    video,
    tools,
    barTools,
    status,
    panel = $bindable(null),
    statsOpen = $bindable(false),
    overlay,
    episodes,
    sources,
    source = null,
    badge = null,
    hasNext = false,
    onnext,
    variants,
    details = null,
    subtitleTools,
    marks = [],
    keepAwake = false,
    loading = false,
    accent = '',
  }: {
    model: PlayerModel;
    title: string;
    subtitle?: string;
    /** Clicking the title opens the title's page (playback continues in the corner player). */
    ontitle?: () => void;
    onclose?: () => void;
    video?: Snippet;
    /** Buttons at the right of the top bar (Pop out). */
    tools?: Snippet;
    /** Buttons at the end of the bottom bar, before Full screen (Mini player). */
    barTools?: Snippet;
    /** A quiet chip after the volume (the P2P status). */
    status?: Snippet;
    /** Which tab of the right panel is open (null: closed). */
    panel?: PanelTab | null;
    statsOpen?: boolean;
    /** Always-visible layer over the video (skip pill, resume prompt, up next, loading and error screens). */
    overlay?: Snippet;
    /** The Episodes tab (movies have none). */
    episodes?: Snippet;
    /** The Sources tab. */
    sources?: Snippet;
    /** The source chip: provider and quality ("Open Movie Archive", "1080p WEB"); opens Sources. */
    source?: { name: string; detail: string } | null;
    /** HD or 4K next to the Sources button. */
    badge?: 'HD' | '4K' | null;
    hasNext?: boolean;
    onnext?: () => void;
    /** Sub / Dub of the title (More menu), when it has both. */
    variants?: { current: 'sub' | 'dub'; onpick: (c: 'sub' | 'dub') => void };
    /** The paused screen's text: the episode's title, "Show · Season 1 · Episode 2 · 2:26" and its description. */
    details?: { title: string; line: string; description: string | null } | null;
    /** Online subtitle searches and "Add a file" for the panel (the session's playback). */
    subtitleTools?: SubtitleTools;
    /** Skip segments drawn as marked sections on the seek bar (seconds). */
    marks?: { start: number; end: number; label: string }[];
    /** Keep the chrome up (the page shows something that needs it). */
    keepAwake?: boolean;
    /** The page's loading or error screen is up: only the top bar (back, title) shows over it. */
    loading?: boolean;
    /** The title kind's accent as CSS variables (`accentStyle(kind)`): anime pink, movies gold. */
    accent?: string;
  } = $props();

  const available = $derived({ episodes: !!episodes, sources: !!sources });
  let speedOpen = $state(false);
  let moreOpen = $state(false);
  let outputOpen = $state(false);
  let shortcutsOpen = $state(false);
  let translateOpen = $state(false);
  const translate = $derived(subtitleTools?.translate);
  let chrome = $state(true);
  let fullscreen = $state(false);
  let idle: ReturnType<typeof setTimeout> | undefined;
  let stats = $state<Record<string, string>>({});
  let volumeBefore = 100;
  const maxVolume = $derived(model.engine?.kind === 'mpv' ? 200 : 100);

  const keepChrome = $derived(
    model.paused ||
      panel !== null ||
      translateOpen ||
      speedOpen ||
      moreOpen ||
      outputOpen ||
      shortcutsOpen ||
      keepAwake ||
      model.phase !== 'ready',
  );

  function wake() {
    chrome = true;
    clearTimeout(idle);
    idle = setTimeout(() => {
      if (!keepChrome) chrome = false;
    }, 2500);
  }

  $effect(() => {
    if (keepChrome) chrome = true;
    else wake();
  });

  // Key feedback: volume, seek and speed show for about a second, top centre.
  let notice = $state<{ kind: 'volume' } | { kind: 'text'; text: string } | null>(null);
  let noticeTimer: ReturnType<typeof setTimeout> | undefined;
  function tell(n: NonNullable<typeof notice>) {
    notice = n;
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => (notice = null), 1000);
  }
  function seekBy(seconds: number) {
    void model.seek(seconds, true);
    tell({ kind: 'text', text: seekNotice(seconds) });
  }
  function volumeBy(delta: number) {
    void model.setVolume(model.volume + delta);
    tell({ kind: 'volume' });
  }
  function speedBy(direction: 1 | -1) {
    const next = stepSpeed(model.speed, direction);
    void model.setSpeed(next);
    tell({ kind: 'text', text: speedText(next) });
  }

  function openTranslate() {
    if (!translate) return;
    panel = null;
    translateOpen = !translateOpen;
  }

  const show = (tab: PanelTab) => (panel = togglePanel(panel, tab, available));

  async function toggleFullscreen() {
    if (!isTauri) {
      if (document.fullscreenElement) await document.exitFullscreen();
      else await document.documentElement.requestFullscreen();
      fullscreen = !!document.fullscreenElement;
      return;
    }
    const { getCurrentWindow } = await import('@tauri-apps/api/window');
    const w = getCurrentWindow();
    fullscreen = !(await w.isFullscreen());
    await w.setFullscreen(fullscreen);
  }

  function toggleMute() {
    if (model.volume > 0) {
      volumeBefore = model.volume;
      void model.setVolume(0);
    } else {
      void model.setVolume(volumeBefore || 100);
    }
  }

  const speedItems = $derived<MenuItem[]>(
    SPEEDS.map((s) => ({
      key: String(s),
      label: s === 1 ? 'Normal' : speedText(s),
      tag: s === 1 ? '1×' : null,
      selected: model.speed === s,
    })),
  );

  // Sound output (Settings › Audio output, the same choice): only mpv can pick one, the webview plays to the system.
  const canPickOutput = $derived(model.engine?.kind === 'mpv');
  const outputItems = $derived<MenuItem[]>(
    audioOutputs.rows.map((r) => ({
      key: r.key,
      label: r.title,
      detail: r.detail,
      icon: outputIcons[r.kind],
      selected: r.selected,
      inert: r.missing,
    })),
  );
  const moreItems = $derived<MenuItem[]>([
    ...(canPickOutput
      ? [
          {
            key: 'output',
            label: 'Sound output',
            detail: audioOutputs.rows.find((r) => r.selected)?.title ?? null,
            selected: false,
          },
        ]
      : []),
    { key: 'stats', label: 'Playback stats', tag: 'I', selected: statsOpen },
    ...(variants
      ? (['sub', 'dub'] as const).map((c) => ({
          key: c,
          label: c === 'sub' ? 'Subtitled' : 'Dubbed',
          selected: variants.current === c,
        }))
      : []),
    { key: 'engine', label: `Engine: ${model.engine?.kind ?? 'none'}`, selected: false, inert: true },
  ]);
  function pickMore(key: string) {
    if (key === 'output') {
      outputOpen = true;
      void audioOutputs.refresh();
    } else if (key === 'stats') statsOpen = !statsOpen;
    else if (key === 'sub' || key === 'dub') variants?.onpick(key);
  }
  function toggleMenu(which: 'speed' | 'more') {
    speedOpen = which === 'speed' ? !speedOpen : false;
    moreOpen = which === 'more' ? !moreOpen : false;
    outputOpen = false;
  }

  // Player shortcuts (plan §1.4): Space/K play, ←/→ 10 s, Shift+←/→ 1 min, ↑/↓ volume, < > speed, F full screen,
  // E episodes, C audio & subtitles, I stats, ? the list.
  $effect(() =>
    keys.push('player', [
      { combo: 'Space', run: () => void model.togglePause(), label: 'Play / pause' },
      { combo: 'K', run: () => void model.togglePause() },
      { combo: 'ArrowLeft', run: () => seekBy(-10), label: 'Back 10 s' },
      { combo: 'ArrowRight', run: () => seekBy(10), label: 'Forward 10 s' },
      { combo: 'Shift+ArrowLeft', run: () => seekBy(-60), label: 'Back 1 min' },
      { combo: 'Shift+ArrowRight', run: () => seekBy(60), label: 'Forward 1 min' },
      { combo: 'ArrowUp', run: () => volumeBy(5), label: 'Volume up' },
      { combo: 'ArrowDown', run: () => volumeBy(-5), label: 'Volume down' },
      { combo: '<', run: () => speedBy(-1), label: 'Slower' },
      { combo: '>', run: () => speedBy(1), label: 'Faster' },
      { combo: 'F', run: () => void toggleFullscreen(), label: 'Full screen' },
      { combo: 'E', run: () => show('episodes'), label: 'Episodes' },
      { combo: 'C', run: () => show('tracks'), label: 'Audio & subtitles' },
      { combo: 'Mod+T', run: () => openTranslate(), label: 'Translate subtitles' },
      { combo: 'T', run: () => openTranslate() },
      { combo: 'I', run: () => (statsOpen = !statsOpen), label: 'Stats' },
      { combo: '?', run: () => (shortcutsOpen = true), label: 'Keyboard shortcuts' },
      { combo: 'Escape', run: () => (fullscreen ? void toggleFullscreen() : onclose?.()) },
    ]),
  );

  $effect(() => {
    if (!statsOpen || !model.engine) return;
    const engine = model.engine;
    const poll = async () => {
      stats = await engine.stats().catch(() => ({}));
    };
    void poll();
    const t = setInterval(poll, 1000);
    return () => clearInterval(t);
  });

  function stageClick(e: MouseEvent) {
    if (e.target === e.currentTarget) void model.togglePause();
  }

  const playing = $derived(!model.paused && model.phase !== 'ended');
  const dimmed = $derived(model.paused && model.phase === 'ready' && !loading);
  const tip = (text: string, shortcut?: string, side: 'top' | 'bottom' = 'top') => ({
    text,
    shortcut,
    side,
    tone: 'dark' as const,
  });
</script>

<div
  class="player"
  class:hidden={!chrome}
  class:mac={isMac}
  class:loading
  class:with-panel={panel !== null}
  role="application"
  aria-label="Video player"
  style={accent}
  onpointermove={wake}
>
  {@render video?.()}

  <div class="scrim" aria-hidden="true"></div>
  {#if dimmed}<div class="dim" aria-hidden="true"></div>{/if}

  <SubtitleOverlay {model} style={settings.value.player.subtitles} lifted={chrome} />

  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions -->
  <div class="stage" onclick={stageClick} ondblclick={() => void toggleFullscreen()}>
    {#if model.waiting && !model.paused}
      <span class="spinner" role="status" aria-label="Loading"></span>
    {:else if dimmed}
      <button
        class="bigplay"
        aria-label="Play"
        onclick={(e) => {
          e.stopPropagation();
          void model.togglePause();
        }}
        ondblclick={(e) => e.stopPropagation()}
      >
        <Play size={34} fill="currentColor" strokeWidth={0} />
      </button>
    {/if}
  </div>

  {#if dimmed && details}
    <div class="paused" aria-live="polite">
      <span class="eyebrow">Paused</span>
      <h1>{details.title}</h1>
      {#if details.line}<p class="line">{details.line}</p>{/if}
      {#if details.description}<p class="about">{details.description}</p>{/if}
    </div>
  {/if}

  {@render overlay?.()}

  <KeyNotice {notice} volume={model.volume} {maxVolume} />

  <header class="top" data-tauri-drag-region>
    <button
      class="round"
      aria-label="Close player"
      use:tooltip={tip('Back', 'Escape', 'bottom')}
      onclick={() => onclose?.()}
    >
      <ChevronLeft size={20} strokeWidth={2.4} />
    </button>
    <div class="titles" data-tauri-drag-region>
      {#if ontitle}
        <button class="titlelink" title="Open the title page" onclick={() => ontitle?.()}>
          <strong>{title}</strong>
        </button>
      {:else}
        <strong>{title}</strong>
      {/if}
      {#if subtitle}<span>{subtitle}</span>{/if}
    </div>
    {#if source && sources}
      <button
        class="chip"
        aria-label="Source {source.name} {source.detail}. Open sources"
        aria-pressed={panel === 'sources'}
        onclick={() => show('sources')}
      >
        <Layers size={14} strokeWidth={2.2} />
        <span class="name">{source.name}</span>
        {#if source.detail}<span class="detail">{source.detail}</span>{/if}
      </button>
    {/if}
    {@render tools?.()}
  </header>

  <footer class="bottom">
    <SeekBar {model} live={chrome} {marks} />
    <div class="bar">
      <div class="group">
        <button
          class="ctl"
          aria-label={playing ? 'Pause' : 'Play'}
          use:tooltip={tip(playing ? 'Pause' : 'Play', 'Space')}
          onclick={() => model.togglePause()}
        >
          {#if playing}<Pause size={22} fill="currentColor" strokeWidth={0} />{:else}<Play
              size={22}
              fill="currentColor"
              strokeWidth={0}
            />{/if}
        </button>
        <button
          class="ctl"
          aria-label="Back 10 seconds"
          use:tooltip={tip('Back 10 s', 'ArrowLeft')}
          onclick={() => seekBy(-10)}
        >
          <RotateCcw size={21} strokeWidth={2.1} />
        </button>
        <button
          class="ctl"
          aria-label="Forward 10 seconds"
          use:tooltip={tip('Forward 10 s', 'ArrowRight')}
          onclick={() => seekBy(10)}
        >
          <RotateCw size={21} strokeWidth={2.1} />
        </button>
        {#if hasNext}
          <button
            class="ctl"
            aria-label="Next episode"
            use:tooltip={tip('Next episode', 'N')}
            onclick={() => onnext?.()}
          >
            <SkipForward size={21} strokeWidth={2.1} />
          </button>
        {/if}
        <button
          class="ctl"
          aria-label={model.volume === 0 ? 'Unmute' : 'Mute'}
          use:tooltip={tip(model.volume === 0 ? 'Unmute' : 'Mute')}
          onclick={toggleMute}
        >
          {#if model.volume === 0}<VolumeX size={21} strokeWidth={2.1} />{:else}<Volume2
              size={21}
              strokeWidth={2.1}
            />{/if}
        </button>
        <input
          class="volume"
          type="range"
          min="0"
          max={maxVolume}
          value={model.volume}
          aria-label="Volume"
          oninput={(e) => model.setVolume(+e.currentTarget.value)}
          style:--v="{(model.volume / maxVolume) * 100}%"
        />
        {@render status?.()}
      </div>

      <div class="group">
        {#if episodes}
          <button
            class="ctl"
            aria-label="Episodes"
            aria-pressed={panel === 'episodes'}
            use:tooltip={tip('Episodes', 'E')}
            onclick={() => show('episodes')}
          >
            <List size={21} strokeWidth={2.1} />
          </button>
        {/if}
        {#if sources}
          <button
            class="ctl"
            aria-label="Sources and quality"
            aria-pressed={panel === 'sources'}
            use:tooltip={tip('Sources and quality')}
            onclick={() => show('sources')}
          >
            <Layers size={21} strokeWidth={2.1} />
            {#if badge}<span class="badge">{badge}</span>{/if}
          </button>
        {/if}
        <button
          class="ctl"
          aria-label="Audio and subtitles"
          aria-pressed={panel === 'tracks'}
          use:tooltip={tip('Audio & subtitles', 'C')}
          onclick={() => show('tracks')}
        >
          <Captions size={22} strokeWidth={2.1} />
        </button>
        <div class="anchor">
          <button
            class="ctl text"
            aria-label="Playback speed"
            aria-haspopup="menu"
            aria-expanded={speedOpen}
            use:tooltip={tip('Speed', '<  >')}
            onclick={() => toggleMenu('speed')}
          >
            {speedText(model.speed)}
          </button>
          <PlayerMenu
            bind:open={speedOpen}
            title="Playback speed"
            items={speedItems}
            onpick={(k) => {
              void model.setSpeed(Number(k));
              tell({ kind: 'text', text: speedText(Number(k)) });
            }}
          />
        </div>
        <div class="anchor">
          <button
            class="ctl"
            aria-label="More"
            aria-haspopup="menu"
            aria-expanded={moreOpen}
            use:tooltip={tip('More')}
            onclick={() => toggleMenu('more')}
          >
            <Ellipsis size={22} strokeWidth={2.6} />
          </button>
          <PlayerMenu bind:open={moreOpen} title="More" items={moreItems} onpick={pickMore} end />
          {#if canPickOutput}
            <PlayerMenu
              bind:open={outputOpen}
              title="Sound output"
              items={outputItems}
              onpick={(k) => audioOutputs.pick(k)}
              wide
              end
              note="Also in Settings › Anime, Movies & TV."
            />
          {/if}
        </div>
        <span class="divider" aria-hidden="true"></span>
        {@render barTools?.()}
        <button
          class="ctl"
          aria-label={fullscreen ? 'Exit full screen' : 'Full screen'}
          use:tooltip={tip(fullscreen ? 'Exit full screen' : 'Full screen', 'F')}
          onclick={toggleFullscreen}
        >
          {#if fullscreen}<Minimize size={20} strokeWidth={2.2} />{:else}<Maximize
              size={20}
              strokeWidth={2.2}
            />{/if}
        </button>
      </div>
    </div>
  </footer>

  {#if statsOpen}
    <dl class="stats" aria-label="Playback stats">
      {#each Object.entries(stats) as [k, v] (k)}
        <dt>{k}</dt>
        <dd>{v}</dd>
      {/each}
    </dl>
  {/if}

  <PlayerPanel bind:tab={panel} {available} {episodes} {sources}>
    {#snippet tracks()}
      <TracksPanel
        {model}
        tools={subtitleTools}
        ontranslate={translate
          ? () => {
              panel = null;
              translateOpen = true;
            }
          : undefined}
      />
    {/snippet}
  </PlayerPanel>
  {#if translate}
    <SubtitleBanner job={translate.job} />
    <TranslatePopover
      bind:open={translateOpen}
      candidates={translate.candidates()}
      embeddedOnly={translate.embeddedOnly()}
      busy={translate.job.phase === 'running'}
      onstart={(a) => void translate.job.start(a)}
    />
  {/if}
  <ShortcutsSheet bind:open={shortcutsOpen} />
</div>

<style>
  .player {
    --panel-width: 400px;
    --panel-inset: 16px;
    --panel-space: 0px;
    --accent: var(--mode-accent, #0a84ff);
    position: fixed;
    inset: 0;
    overflow: hidden;
    color: #fff;
    font-family: var(--font-sans);
    user-select: none;
  }
  /* The bars and the subtitles end at the panel's left edge. */
  .player.with-panel {
    --panel-space: calc(var(--panel-width) + var(--panel-inset) * 2);
  }
  .player.hidden {
    cursor: none;
  }
  .scrim,
  .top,
  .bottom,
  .paused {
    transition: opacity var(--dur-base) var(--ease-out);
  }
  .hidden .scrim,
  .hidden .top,
  .hidden .bottom,
  .loading .bottom {
    opacity: 0;
    pointer-events: none;
  }
  /* The iOS scrims: dark top 150 px, a light veil, dark bottom 190 px (gradients, not blur). */
  .scrim {
    position: absolute;
    inset: 0;
    pointer-events: none;
    background:
      linear-gradient(to bottom, rgb(0 0 0 / 0.7), transparent 150px),
      linear-gradient(to top, rgb(0 0 0 / 0.8), transparent 190px), rgb(0 0 0 / 0.18);
  }
  /* Paused: the video dims so the title and the play button read. */
  .dim {
    position: absolute;
    inset: 0;
    pointer-events: none;
    background: rgb(0 0 0 / 0.38);
  }
  .stage {
    position: absolute;
    inset: 0 var(--panel-space) 0 0;
    display: grid;
    place-items: center;
  }
  .bigplay {
    display: grid;
    place-items: center;
    width: 88px;
    height: 88px;
    padding-left: 4px;
    border-radius: 50%;
    border: 1px solid rgb(255 255 255 / 0.1);
    background: rgb(52 44 44 / 0.72);
    box-shadow: 0 8px 30px rgb(0 0 0 / 0.35);
    color: #fff;
    cursor: pointer;
    transition: transform var(--dur-fast) var(--ease-spring);
  }
  .bigplay:hover {
    transform: scale(1.05);
  }
  .bigplay:active {
    transform: scale(0.97);
  }
  .spinner {
    width: 44px;
    height: 44px;
    border-radius: 50%;
    border: 3px solid rgb(255 255 255 / 0.25);
    border-top-color: #fff;
    animation: spin 0.8s linear infinite;
    pointer-events: none;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .paused {
    position: absolute;
    left: 28px;
    bottom: 104px;
    right: calc(var(--panel-space) + 28px);
    max-width: 620px;
    display: grid;
    gap: 6px;
    pointer-events: none;
  }
  .hidden .paused {
    opacity: 0;
  }
  .paused .eyebrow {
    font: 650 13px/1 var(--font-sans);
    letter-spacing: 0.08em;
    text-transform: uppercase;
    color: rgb(235 235 245 / 0.72);
  }
  .paused h1 {
    margin: 0;
    font: var(--weight-title1) var(--text-title1) / var(--leading-title1) var(--font-sans);
    letter-spacing: var(--tracking-title1);
    text-shadow: 0 2px 12px rgb(0 0 0 / 0.5);
  }
  .paused .line {
    margin: 0;
    font: 500 15px/1.3 var(--font-sans);
    color: rgb(235 235 245 / 0.78);
  }
  .paused .about {
    display: -webkit-box;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
    margin: 8px 0 0;
    font: 400 15px/1.5 var(--font-sans);
    color: rgb(255 255 255 / 0.92);
  }
  .top {
    z-index: 3;
    position: absolute;
    top: 0;
    left: 0;
    right: var(--panel-space);
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 18px 24px 0;
  }
  .mac .top {
    padding-left: 92px; /* clear of the traffic lights */
  }
  .titles {
    flex: 1;
    min-width: 0;
    display: grid;
    gap: 2px;
  }
  .titles strong {
    font: 600 17px/1.2 var(--font-sans);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .titles span {
    font: 500 13px/1.2 var(--font-sans);
    color: rgb(235 235 245 / 0.72);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .round,
  .top :global(.tool) {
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
  .round:hover,
  .top :global(.tool:hover) {
    background: rgb(70 70 78 / 0.75);
  }
  .chip {
    display: flex;
    align-items: center;
    gap: 8px;
    flex: none;
    max-width: 380px;
    height: 36px;
    padding: 0 14px 0 12px;
    border-radius: 18px;
    border: 1px solid rgb(255 255 255 / 0.1);
    background: rgb(30 30 34 / 0.62);
    color: #fff;
    font: 500 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .chip:hover,
  .chip[aria-pressed='true'] {
    background: rgb(70 70 78 / 0.75);
  }
  .chip .name {
    font-weight: 600;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .chip .detail {
    flex: none;
    color: rgb(235 235 245 / 0.72);
  }
  .round:focus-visible,
  .chip:focus-visible,
  .ctl:focus-visible,
  .titlelink:focus-visible,
  .bigplay:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 2px;
  }
  .bottom {
    z-index: 3;
    position: absolute;
    left: 0;
    right: var(--panel-space);
    bottom: 0;
    display: grid;
    gap: 6px;
    padding: 0 28px 20px;
  }
  .bar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
  }
  .group {
    display: flex;
    align-items: center;
    gap: 2px;
    min-width: 0;
  }
  .ctl {
    position: relative;
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 6px;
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
  .ctl:hover,
  .ctl[aria-pressed='true'],
  .ctl[aria-expanded='true'] {
    background: rgb(255 255 255 / 0.14);
  }
  .ctl.text {
    font: 600 15px/1 var(--font-sans);
    font-variant-numeric: tabular-nums;
  }
  .badge {
    padding: 3px 5px;
    border: 1.5px solid #fff;
    border-radius: 4px;
    font: 800 10px/1 var(--font-sans);
    letter-spacing: 0.02em;
  }
  .divider {
    width: 1px;
    height: 22px;
    margin: 0 4px;
    background: rgb(255 255 255 / 0.18);
  }
  /* A control-bar button with a menu above it (speed, more). */
  .anchor {
    position: relative;
  }
  .volume {
    width: 88px;
    height: 4px;
    margin: 0 10px 0 4px;
    appearance: none;
    border-radius: 2px;
    background: linear-gradient(to right, #fff var(--v), rgb(255 255 255 / 0.25) var(--v));
    cursor: pointer;
  }
  .volume::-webkit-slider-thumb {
    appearance: none;
    width: 12px;
    height: 12px;
    border-radius: 50%;
    background: #fff;
  }
  .volume:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 4px;
  }
  .stats {
    position: absolute;
    top: 76px;
    left: 28px;
    display: grid;
    grid-template-columns: auto auto;
    gap: 3px 12px;
    margin: 0;
    padding: 12px 14px;
    border-radius: 14px;
    background: rgb(10 10 12 / 0.78);
    border: 1px solid rgb(255 255 255 / 0.1);
    font: 500 11.5px/1.35 var(--font-mono);
  }
  .stats dt {
    color: rgb(255 255 255 / 0.65);
  }
  .stats dd {
    margin: 0;
  }
  .titlelink {
    all: unset;
    cursor: pointer;
    text-align: left;
    border-radius: 4px;
  }
  .titlelink:hover strong {
    text-decoration: underline;
  }
  @media (prefers-reduced-motion: reduce) {
    .scrim,
    .top,
    .bottom,
    .paused,
    .bigplay {
      transition: none;
    }
    .spinner {
      animation-duration: 3s;
    }
  }
</style>
