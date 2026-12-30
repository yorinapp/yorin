<script lang="ts">
  import Hls from 'hls.js';
  import { onMount } from 'svelte';
  import Icon from '$ds/components/Icon.svelte';
  import type { Stream } from './api';
  import { position, pref, resumeAt, savePosition, setPref, time } from './store';

  let {
    stream,
    source,
    episode,
    onfail,
    onnext,
  }: {
    stream: Stream;
    source: string;
    episode: string;
    onfail: () => void;
    onnext?: () => void;
  } = $props();

  let box = $state<HTMLDivElement>();
  let video = $state<HTMLVideoElement>();
  let hls: Hls | null = null;
  let paused = $state(true);
  let waiting = $state(true);
  let now = $state(0);
  let length = $state(0);
  let volume = $state(Number(pref('volume') ?? 1));
  let muted = $state(false);
  let idle = $state(false);
  let levels = $state<{ index: number; label: string }[]>([]);
  let level = $state(-1);
  // svelte-ignore state_referenced_locally
  const tracks = stream.subtitles;
  let subtitle = $state(initialSubtitle());
  let lastSave = 0;
  let hideTimer: ReturnType<typeof setTimeout>;

  function initialSubtitle() {
    const wanted = pref('subtitle');
    if (wanted === 'off') return -1;
    const by = (f: (t: Stream['subtitles'][number]) => boolean) => tracks.findIndex(f);
    const same = by((t) => t.label === wanted);
    if (same >= 0) return same;
    const preset = by((t) => t.default);
    if (preset >= 0) return preset;
    return by((t) => /^en|english/i.test(t.lang ?? t.label));
  }

  onMount(() => {
    const el = video!;
    const resume = resumeAt(position(source, episode));
    let recovered = false;
    el.volume = volume;
    const native = () => {
      el.src = stream.url;
      if (resume) el.addEventListener('loadedmetadata', () => (el.currentTime = resume), { once: true });
      el.addEventListener('error', onfail);
    };
    if (stream.container !== 'mp4' && Hls.isSupported()) {
      hls = new Hls({ startPosition: resume || -1 });
      hls.on(Hls.Events.MANIFEST_PARSED, () => {
        levels = hls!.levels.map((l, index) => ({
          index,
          label: l.height ? `${l.height}p` : `${Math.round(l.bitrate / 1000)} kbps`,
        }));
        play();
      });
      hls.on(Hls.Events.ERROR, (_, data) => {
        if (!data.fatal) return;
        if (data.type === Hls.ErrorTypes.MEDIA_ERROR && !recovered) {
          recovered = true;
          hls!.recoverMediaError();
          return;
        }
        // An "unknown" link may be a plain file rather than a playlist.
        if (stream.container === 'unknown' && data.details === Hls.ErrorDetails.MANIFEST_PARSING_ERROR) {
          hls!.destroy();
          hls = null;
          native();
          play();
          return;
        }
        onfail();
      });
      hls.loadSource(stream.url);
      hls.attachMedia(el);
    } else {
      // MP4 everywhere, and HLS on iPhones without Media Source.
      native();
      play();
    }
    showSubtitle();
    const leave = () => save(true);
    window.addEventListener('pagehide', leave);
    return () => {
      window.removeEventListener('pagehide', leave);
      clearTimeout(hideTimer);
      el.removeEventListener('error', onfail);
      save(true);
      hls?.destroy();
      el.removeAttribute('src');
      el.load();
    };
  });

  /** Browsers may refuse to start with sound: then the big play button waits. */
  function play() {
    video?.play().catch(() => (waiting = false));
  }
  function toggle() {
    if (!video) return;
    if (video.paused) play();
    else video.pause();
  }
  function seek(to: number) {
    if (video && length) video.currentTime = Math.min(Math.max(to, 0), length);
  }
  function save(force = false) {
    if (!video || !video.currentTime || !video.duration) return;
    if (!force && Date.now() - lastSave < 5000) return;
    lastSave = Date.now();
    savePosition(source, episode, { at: video.currentTime, length: video.duration });
  }
  function setVolume(v: number) {
    volume = Math.min(1, Math.max(0, v));
    muted = false;
    if (video) {
      video.volume = volume;
      video.muted = false;
    }
    setPref('volume', String(volume));
  }
  function showSubtitle() {
    const list = video?.textTracks;
    if (!list) return;
    for (let i = 0; i < list.length; i++) list[i]!.mode = i === subtitle ? 'showing' : 'disabled';
  }
  function pickSubtitle(i: number) {
    subtitle = i;
    setPref('subtitle', i < 0 ? 'off' : (tracks[i]?.label ?? 'off'));
    showSubtitle();
  }
  function pickLevel(i: number) {
    level = i;
    if (hls) hls.currentLevel = i;
  }
  function fullscreen() {
    if (document.fullscreenElement) void document.exitFullscreen();
    else if (box?.requestFullscreen) void box.requestFullscreen();
    // iPhone: only the video itself goes full screen.
    else (video as unknown as { webkitEnterFullscreen?: () => void } | undefined)?.webkitEnterFullscreen?.();
  }
  function wake() {
    idle = false;
    clearTimeout(hideTimer);
    hideTimer = setTimeout(() => (idle = true), 3000);
  }

  const skip = $derived(stream.skips.find((s) => now * 1000 >= s.startMs && now * 1000 < s.endMs - 1000));
  const skipName = (type: string) =>
    ({ op: 'intro', opening: 'intro', ed: 'outro', ending: 'outro', recap: 'recap' })[type] ?? 'section';

  function keys(e: KeyboardEvent) {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    const tag = (e.target as HTMLElement).tagName;
    if (tag === 'SELECT' || tag === 'INPUT') return;
    const action: Record<string, () => void> = {
      ' ': toggle,
      k: toggle,
      ArrowLeft: () => seek(now - 10),
      ArrowRight: () => seek(now + 10),
      ArrowUp: () => setVolume(volume + 0.1),
      ArrowDown: () => setVolume(volume - 0.1),
      f: fullscreen,
      m: () => {
        muted = !muted;
        if (video) video.muted = muted;
      },
    };
    const run = action[e.key.length === 1 ? e.key.toLowerCase() : e.key];
    if (!run) return;
    e.preventDefault();
    wake();
    run();
  }
</script>

<svelte:window onkeydown={keys} />

<!-- svelte-ignore a11y_no_static_element_interactions -->
<div class="player" class:idle={idle && !paused} bind:this={box} onpointermove={wake} onpointerdown={wake}>
  <!-- svelte-ignore a11y_media_has_caption -->
  <video
    bind:this={video}
    playsinline
    onclick={(e) => {
      // On a touch screen the first tap only brings the controls back.
      if ((e as unknown as PointerEvent).pointerType !== 'touch') toggle();
    }}
    ondblclick={fullscreen}
    onplay={() => (paused = false)}
    onpause={() => {
      paused = true;
      save(true);
    }}
    onwaiting={() => (waiting = true)}
    onplaying={() => (waiting = false)}
    oncanplay={() => (waiting = false)}
    ontimeupdate={() => {
      now = video!.currentTime;
      save();
    }}
    ondurationchange={() => (length = Number.isFinite(video!.duration) ? video!.duration : 0)}
    onloadedmetadata={showSubtitle}
    onended={() => onnext?.()}
  >
    {#each tracks as t, i (t.url)}
      <track kind="subtitles" src={t.url} label={t.label} srclang={t.lang ?? 'und'} default={i === subtitle} />
    {/each}
  </video>

  {#if waiting}<span class="spin" aria-label="Loading"></span>{/if}
  {#if paused && !waiting}
    <button type="button" class="big" aria-label="Play" onclick={toggle}><Icon name="play" size={30} fill /></button>
  {/if}
  {#if skip}
    <button type="button" class="skip" onclick={() => seek(skip.endMs / 1000)}>
      Skip {skipName(skip.type)}
    </button>
  {/if}

  <div class="bar">
    <input
      class="seek"
      type="range"
      min="0"
      max={length || 1}
      step="0.1"
      value={now}
      aria-label="Position"
      style:--done="{length ? (now / length) * 100 : 0}%"
      oninput={(e) => seek(Number(e.currentTarget.value))}
    />
    <div class="row">
      <button type="button" aria-label={paused ? 'Play' : 'Pause'} onclick={toggle}>
        <Icon name={paused ? 'play' : 'pause'} size={20} fill />
      </button>
      <button type="button" aria-label="Back 10 seconds" onclick={() => seek(now - 10)}>-10</button>
      <button type="button" aria-label="Forward 10 seconds" onclick={() => seek(now + 10)}>+10</button>
      <span class="clock tabular">{time(now)} / {time(length)}</span>
      <span class="grow"></span>
      {#if tracks.length}
        <select
          aria-label="Subtitles"
          value={subtitle}
          onchange={(e) => pickSubtitle(Number(e.currentTarget.value))}
        >
          <option value={-1}>Subtitles off</option>
          {#each tracks as t, i (t.url)}<option value={i}>{t.label}</option>{/each}
        </select>
      {/if}
      {#if levels.length > 1}
        <select aria-label="Quality" value={level} onchange={(e) => pickLevel(Number(e.currentTarget.value))}>
          <option value={-1}>Auto</option>
          {#each levels as l (l.index)}<option value={l.index}>{l.label}</option>{/each}
        </select>
      {/if}
      <input
        class="vol"
        type="range"
        min="0"
        max="1"
        step="0.05"
        value={muted ? 0 : volume}
        aria-label="Volume"
        oninput={(e) => setVolume(Number(e.currentTarget.value))}
      />
      <button type="button" aria-label="Full screen" onclick={fullscreen}>
        <Icon name="maximize" size={18} />
      </button>
    </div>
  </div>
</div>

<style>
  .player {
    position: relative;
    width: 100%;
    height: 100%;
    background: #000;
    color: #fff;
    overflow: hidden;
    user-select: none;
    -webkit-user-select: none;
  }
  .player.idle {
    cursor: none;
  }
  video {
    width: 100%;
    height: 100%;
    display: block;
  }
  .bar {
    position: absolute;
    inset: auto 0 0;
    padding: var(--space-7) var(--space-3) var(--space-2);
    background: linear-gradient(transparent, rgb(0 0 0 / 0.8));
    transition: opacity var(--dur-slow);
  }
  .idle .bar {
    opacity: 0;
    pointer-events: none;
  }
  .row {
    display: flex;
    align-items: center;
    gap: var(--space-2);
  }
  .grow {
    flex: 1;
  }
  .clock {
    font-size: var(--text-caption);
    white-space: nowrap;
  }
  button {
    display: grid;
    place-items: center;
    min-width: 36px;
    height: 36px;
    border: none;
    border-radius: var(--radius-pill);
    background: none;
    color: #fff;
    font-size: var(--text-caption);
    font-weight: 700;
  }
  button:hover {
    background: rgb(255 255 255 / 0.16);
  }
  select {
    max-width: 130px;
    height: 30px;
    border: none;
    border-radius: var(--radius-sm);
    background: rgb(255 255 255 / 0.16);
    color: #fff;
    font-size: var(--text-caption);
  }
  option {
    color: #000;
  }
  input[type='range'] {
    accent-color: var(--mode-accent);
    cursor: pointer;
  }
  .seek {
    width: 100%;
    margin: 0;
  }
  .vol {
    width: 80px;
  }
  .big,
  .skip {
    position: absolute;
    background: var(--scrim-glass-strong);
  }
  .big {
    inset: 0;
    margin: auto;
    width: 72px;
    height: 72px;
  }
  .skip {
    right: var(--space-4);
    bottom: 96px;
    padding: 0 18px;
    background: var(--mode-accent);
  }
  .spin {
    position: absolute;
    inset: 0;
    margin: auto;
    width: 40px;
    height: 40px;
    border: 3px solid rgb(255 255 255 / 0.25);
    border-top-color: var(--mode-accent);
    border-radius: 50%;
    animation: yorin-spin 0.8s linear infinite;
  }
  @media (max-width: 560px) {
    .vol,
    .row button[aria-label$='seconds'] {
      display: none;
    }
  }
</style>
