<script lang="ts">
  import Check from '@lucide/svelte/icons/check';
  import ChevronDown from '@lucide/svelte/icons/chevron-down';
  import ChevronLeft from '@lucide/svelte/icons/chevron-left';
  import ChevronRight from '@lucide/svelte/icons/chevron-right';
  import Clock from '@lucide/svelte/icons/clock';
  import Languages from '@lucide/svelte/icons/languages';
  import LoaderCircle from '@lucide/svelte/icons/loader-circle';
  import Type from '@lucide/svelte/icons/type';
  import Minus from '@lucide/svelte/icons/minus';
  import Plus from '@lucide/svelte/icons/plus';
  import RotateCcw from '@lucide/svelte/icons/rotate-ccw';
  import Search from '@lucide/svelte/icons/search';
  import { keys } from '$lib/keys/scopes.svelte';
  import Kbd from '$lib/ds/components/Kbd.svelte';
  import { systemLanguage } from '$lib/media/languages';
  import type { SubtitleCatFile } from '$lib/media/types';
  import { settings } from '$lib/settings/settings.svelte';
  import SubtitlePreview from './SubtitlePreview.svelte';
  import SubtitleStyleControls from './SubtitleStyleControls.svelte';
  import { trackLabel, type PlayerModel } from './model.svelte';
  import type { SubtitleStyle } from './subtitles';
  import {
    filterTracks,
    inLanguages,
    langFlag,
    languagesChosen,
    sectionOf,
    subtitleLangName,
    wantedLanguages,
    type SubtitleSection,
  } from './subtitle-langs';
  import type { SubtitleTools } from './subtitle-tools';
  import type { Track } from './types';

  /**
   * The "Audio & subs" tab of the player panel: audio tracks, then subtitles in one list (Off, embedded, from the
   * stream, online, custom; the selected one with an accent check), Find online (OpenSubtitles and SubtitleCat) and
   * Add a file, then Translate subtitles, Timing (the delay) and Look (the style, a view of its own; Esc goes back).
   * The "Subtitle languages" filter online results, and once the user chose a list also the embedded and stream
   * tracks (no language: under "Other"); "Show all languages" lists the rest.
   */
  let {
    model,
    tools,
    ontranslate,
  }: {
    model: PlayerModel;
    tools?: SubtitleTools;
    /** "Translate subtitles" (opens the translate popover). */
    ontranslate?: () => void;
  } = $props();

  let styling = $state(false);
  let allLanguages = $state(false);
  let openRelease = $state<string | null>(null);
  // Esc goes back from the style view first (the panel's own Esc, which closes it, sits below this scope).
  $effect(() => {
    if (!styling) return;
    return keys.push('player-panel-style', [
      { combo: 'Escape', run: () => (styling = false), inInputs: true },
    ]);
  });

  const style = $derived(settings.value.player.subtitles);
  function setStyle(next: SubtitleStyle) {
    settings.set('player', { ...settings.value.player, subtitles: next });
  }

  const noSubtitle = $derived(!model.subtitleTracks.some((t) => t.selected));
  const added = $derived(tools?.addedSubs ?? []);
  const sections = $derived.by(() => {
    const by: Record<SubtitleSection, Track[]> = { embedded: [], stream: [], online: [], custom: [] };
    for (const t of model.subtitleTracks) by[sectionOf(t, added)].push(t);
    return by;
  });

  const wanted = $derived(wantedLanguages(settings.value.player.subtitleLanguages, systemLanguage()));
  const chosen = $derived(languagesChosen(settings.value.player.subtitleLanguages));
  const filtered = $derived({
    embedded: filterTracks(
      sections.embedded,
      (t) => t.lang,
      wanted,
      chosen && !allLanguages,
      (t) => t.selected,
    ),
    stream: filterTracks(
      sections.stream,
      (t) => t.lang,
      wanted,
      chosen && !allLanguages,
      (t) => t.selected,
    ),
  });
  const hiddenTracks = $derived(
    chosen
      ? filterTracks(
          [...sections.embedded, ...sections.stream],
          (t) => t.lang,
          wanted,
          true,
          (t) => t.selected,
        ).hidden.length
      : 0,
  );
  const openSubs = $derived(tools?.moreSubs ?? null);
  const shownOpenSubs = $derived(
    openSubs ? (allLanguages ? openSubs : inLanguages(openSubs, (s) => s.lang, wanted)) : null,
  );
  const catFiles = (url: string) => {
    const f = tools?.catFiles[url];
    return Array.isArray(f) ? (allLanguages ? f : inLanguages(f, (x) => x.lang, wanted)) : f;
  };
  const hiddenCount = $derived.by(() => {
    let n = hiddenTracks;
    if (openSubs && shownOpenSubs) n += openSubs.length - shownOpenSubs.length;
    for (const f of Object.values(tools?.catFiles ?? {}))
      if (Array.isArray(f)) n += f.length - inLanguages(f, (x) => x.lang, wanted).length;
    return n;
  });

  function trackName(t: Track) {
    const name = subtitleLangName(t.lang);
    const title = (t.title ?? '').replace(/^(Custom|SubtitleCat) · /, '');
    if (!name) return { main: title || `Track ${t.id}`, detail: null };
    return {
      main: name,
      detail: title && !title.toLowerCase().includes(name.toLowerCase()) ? title : null,
    };
  }

  /** "Find online": both searches at once (OpenSubtitles and SubtitleCat), each with its own results below. */
  function findOnline() {
    if (!tools) return;
    void tools.findMoreSubtitles();
    void tools.searchSubtitleCat();
  }

  const pickCat = (f: SubtitleCatFile) => void tools?.loadSubtitleCat(f);
</script>

{#snippet trackRow(t: Track, where: string)}
  {@const n = trackName(t)}
  <button
    class="row"
    role="radio"
    aria-checked={t.selected}
    class:on={t.selected}
    onclick={() => model.setSubtitle(t.id)}
  >
    <span class="label">
      <span class="main">{n.main}</span>
      <span class="detail">{n.detail ?? where}</span>
    </span>
    {#if t.codec}<span class="meta">{t.codec.toUpperCase()}</span>{/if}
    <span class="check">
      {#if t.selected}<Check size={17} strokeWidth={2.8} />{/if}
    </span>
  </button>
{/snippet}

{#if styling}
  <div class="view">
    <button class="back" onclick={() => (styling = false)}>
      <ChevronLeft size={18} strokeWidth={2.4} /> Back
    </button>
    <h2>Subtitle look</h2>
    <div class="style">
      <SubtitlePreview {style} />
      <SubtitleStyleControls {style} onchange={setStyle} tone="player" />
    </div>
  </div>
{:else}
  <div class="view">
    <h3>Audio</h3>
    <div class="card" role="radiogroup" aria-label="Audio">
      {#each model.audioTracks as t (t.id)}
        <button
          class="row"
          role="radio"
          aria-checked={t.selected}
          class:on={t.selected}
          onclick={() => model.setAudio(t.id)}
        >
          <span class="label">
            <span class="main">{trackLabel(t)}</span>
            {#if t.codec}<span class="detail">{t.codec}</span>{/if}
          </span>
          <span class="check">
            {#if t.selected}<Check size={17} strokeWidth={2.8} />{/if}
          </span>
        </button>
      {:else}
        <p class="empty">No audio tracks</p>
      {/each}
    </div>

    <h3>Subtitles</h3>
    <div class="card" role="radiogroup" aria-label="Subtitles">
      <button
        class="row"
        role="radio"
        aria-checked={noSubtitle}
        class:on={noSubtitle}
        onclick={() => model.setSubtitle(null)}
      >
        <span class="label"><span class="main">Off</span></span>
        <span class="check">
          {#if noSubtitle}<Check size={17} strokeWidth={2.8} />{/if}
        </span>
      </button>
      {#each ['embedded', 'stream'] as const as key (key)}
        {@const f = filtered[key]}
        {#each [...f.shown, ...f.other] as t (t.id)}{@render trackRow(
            t,
            key === 'embedded' ? 'Embedded' : 'From the stream',
          )}{/each}
      {/each}
      {#each sections.online as t (t.id)}{@render trackRow(t, 'Online')}{/each}
      {#each sections.custom as t (t.id)}{@render trackRow(t, 'Added file')}{/each}
    </div>
    {#if tools?.subBusy}
      <p class="busy"><LoaderCircle size={13} class="spin" /> Loading {tools.subBusy}…</p>
    {/if}

    {#if tools}
      <div class="actions">
        <button class="act" disabled={tools.moreLoading || tools.catLoading} onclick={findOnline}>
          {#if tools.moreLoading || tools.catLoading}<LoaderCircle size={15} class="spin" />{:else}<Search
              size={15}
            />{/if}
          Find online
        </button>
        <button class="act" onclick={() => void tools.loadSubtitleFile()}>
          <Plus size={15} /> Add a file
        </button>
      </div>

      {#if shownOpenSubs}
        <p class="source">OpenSubtitles</p>
        <div class="card">
          {#each shownOpenSubs as s (s.id)}
            {@const on = added.some((x) => x.id === s.id)}
            <button class="row" class:on onclick={() => void tools.addSubtitle(s)}>
              <span class="label">
                <span class="main">{subtitleLangName(s.lang) ?? s.label}</span>
                {#if subtitleLangName(s.lang)}<span class="detail">{s.label}</span>{/if}
              </span>
              <span class="check">
                {#if on}<Check size={16} strokeWidth={2.8} />{/if}
              </span>
            </button>
          {:else}
            <p class="empty">
              {openSubs?.length ? 'None in your subtitle languages' : 'Nothing on OpenSubtitles for this'}
            </p>
          {/each}
        </div>
      {/if}

      {#if tools.catError}
        <p class="empty">SubtitleCat: {tools.catError}</p>
      {:else if tools.catReleases}
        <p class="source">SubtitleCat</p>
        <div class="card">
          {#each tools.catReleases.slice(0, 12) as r (r.url)}
            {@const files = catFiles(r.url)}
            {@const expanded = openRelease === r.url || (openRelease === null && r === tools.catReleases[0])}
            <button
              class="row"
              aria-expanded={expanded}
              onclick={() => {
                openRelease = expanded ? '' : r.url;
                if (!expanded) void tools.openCatRelease(r.url);
              }}
            >
              <span class="label">
                <span class="main">{r.title}</span>
                <span class="detail">
                  {[r.original && `from ${r.original}`, r.languages && `${r.languages} languages`, r.size]
                    .filter(Boolean)
                    .join(' · ')}
                </span>
              </span>
              <span class="check" class:turned={expanded}><ChevronDown size={15} /></span>
            </button>
            {#if expanded}
              <div class="files">
                {#if files === 'loading' || files === undefined}
                  <p class="empty"><LoaderCircle size={13} class="spin" /> Reading languages…</p>
                {:else if !Array.isArray(files)}
                  <p class="empty">{files.error}</p>
                {:else}
                  {#each files as f (f.url)}
                    <button class="chip" onclick={() => pickCat(f)}>
                      <span aria-hidden="true">{langFlag(f.lang)}</span>
                      {f.name}
                    </button>
                  {:else}
                    <p class="empty">No files in your subtitle languages</p>
                  {/each}
                {/if}
              </div>
            {/if}
          {:else}
            <p class="empty">Nothing on SubtitleCat for this</p>
          {/each}
        </div>
      {/if}
      <p class="hint">
        .srt, .vtt, .ass, .ssa, .sub or a zipped .srt. You can also drop a file on the player.
      </p>
    {/if}

    {#if hiddenCount > 0 || allLanguages}
      <div class="langs-line">
        {#if allLanguages}
          <span>Showing all languages</span>
        {:else}
          <span>{hiddenCount} more in other languages</span>
        {/if}
        <button class="toggle" onclick={() => (allLanguages = !allLanguages)}>
          {allLanguages ? 'Only my subtitle languages' : 'Show all languages'}
        </button>
      </div>
    {/if}

    <div class="card list">
      {#if ontranslate}
        <button class="row line" onclick={ontranslate}>
          <span class="glyph"><Languages size={17} /></span>
          <span class="label"><span class="main">Translate subtitles</span></span>
          <Kbd combo="Mod+T" />
          <span class="check"><ChevronRight size={16} strokeWidth={2.4} /></span>
        </button>
      {/if}
      {#if model.engine}
        <div class="row line static">
          <span class="glyph"><Clock size={17} /></span>
          <span class="label"><span class="main">Timing</span></span>
          <div class="stepper">
            <button aria-label="Earlier" onclick={() => model.setSubDelay(model.subDelay - 0.1)}>
              <Minus size={14} />
            </button>
            <span>{model.subDelay > 0 ? '+' : ''}{model.subDelay.toFixed(1)} s</span>
            <button aria-label="Later" onclick={() => model.setSubDelay(model.subDelay + 0.1)}>
              <Plus size={14} />
            </button>
            <button
              class="reset"
              aria-label="Reset delay"
              disabled={model.subDelay === 0}
              onclick={() => model.setSubDelay(0)}
            >
              <RotateCcw size={13} />
            </button>
          </div>
        </div>
      {/if}
      <button class="row line" onclick={() => (styling = true)}>
        <span class="glyph"><Type size={17} /></span>
        <span class="label">
          <span class="main">Look</span>
          <span class="detail">{style.size} pt</span>
        </span>
        <span class="check"><ChevronRight size={16} strokeWidth={2.4} /></span>
      </button>
    </div>
  </div>
{/if}

<style>
  .view {
    display: flex;
    flex-direction: column;
    gap: 6px;
    padding: 0 14px 18px;
    --accent: var(--mode-accent, #0a84ff);
  }
  h2 {
    margin: 4px 4px 6px;
    font: 700 17px/1.2 var(--font-sans);
  }
  h3 {
    margin: 10px 4px 2px;
    font: 600 12px/1 var(--font-sans);
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: rgb(235 235 245 / 0.64);
  }
  .card {
    border-radius: 14px;
    background: rgb(255 255 255 / 0.06);
    overflow: hidden;
  }
  .card > :global(.row + .row),
  .card > :global(.row + div),
  .card > :global(div + .row) {
    border-top: 1px solid rgb(255 255 255 / 0.08);
  }
  .source {
    margin: 10px 4px 0;
    font: 600 11px/1 var(--font-sans);
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: rgb(235 235 245 / 0.64);
  }
  .busy {
    display: flex;
    align-items: center;
    gap: 6px;
    margin: 6px 4px 0;
    font: 500 12.5px/1.3 var(--font-sans);
    color: rgb(235 235 245 / 0.75);
  }
  .back {
    display: flex;
    align-items: center;
    gap: 2px;
    align-self: flex-start;
    padding: 4px 6px 4px 0;
    border: 0;
    background: transparent;
    color: #fff;
    font: 600 14px/1 var(--font-sans);
    cursor: pointer;
  }
  .style {
    display: grid;
    gap: 18px;
    padding: 4px 2px;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 10px;
    width: 100%;
    min-height: 52px;
    padding: 8px 14px;
    border: 0;
    background: transparent;
    color: #fff;
    font: 500 15px/1.2 var(--font-sans);
    text-align: left;
    cursor: pointer;
    transition: background var(--dur-fast) var(--ease-out);
  }
  .row:hover:not(.static) {
    background: rgb(255 255 255 / 0.07);
  }
  .row:focus-visible,
  .act:focus-visible,
  .chip:focus-visible,
  .toggle:focus-visible,
  .back:focus-visible,
  .stepper button:focus-visible {
    outline: 2px solid #fff;
    outline-offset: -2px;
  }
  .row.static {
    cursor: default;
  }
  .row.line {
    min-height: 46px;
  }
  .row.on .check {
    color: var(--accent);
  }
  .label {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 3px;
  }
  .main,
  .detail {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .main {
    font-weight: 600;
  }
  .detail {
    font: 500 13px/1.2 var(--font-sans);
    color: rgb(235 235 245 / 0.64);
  }
  .meta {
    padding: 3px 7px;
    border-radius: 6px;
    background: rgb(255 255 255 / 0.1);
    font: 600 11px/1 var(--font-sans);
    color: rgb(255 255 255 / 0.75);
  }
  .check {
    display: grid;
    place-items: center;
    width: 18px;
    color: rgb(235 235 245 / 0.64);
    transition: transform var(--dur-fast);
  }
  .check.turned {
    transform: rotate(180deg);
  }
  .glyph {
    display: grid;
    place-items: center;
    flex: none;
    width: 22px;
    color: var(--accent);
  }
  .actions {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 8px;
    margin-top: 6px;
  }
  .act {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 7px;
    height: 38px;
    padding: 0 10px;
    border: 0;
    border-radius: 10px;
    background: rgb(255 255 255 / 0.1);
    color: #fff;
    font: 600 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .act:hover:not(:disabled) {
    background: rgb(255 255 255 / 0.17);
  }
  .act:disabled {
    opacity: 0.6;
    cursor: default;
  }
  .files {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    padding: 4px 14px 10px;
  }
  .chip {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    height: 28px;
    padding: 0 10px;
    border: 0;
    border-radius: 999px;
    background: rgb(255 255 255 / 0.1);
    color: #fff;
    font: 550 12.5px/1 var(--font-sans);
    cursor: pointer;
  }
  .chip:hover {
    background: rgb(255 255 255 / 0.18);
  }
  .langs-line {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: 10px;
    margin: 4px 4px 0;
    font: 500 12.5px/1.3 var(--font-sans);
    color: rgb(235 235 245 / 0.64);
  }
  .toggle {
    flex: none;
    padding: 0;
    border: 0;
    background: none;
    color: var(--accent);
    filter: brightness(1.35);
    font: 600 12.5px/1.2 var(--font-sans);
    cursor: pointer;
  }
  .toggle:hover {
    text-decoration: underline;
  }
  .hint {
    margin: 4px 4px 0;
    font: 500 11.5px/1.35 var(--font-sans);
    color: rgb(235 235 245 / 0.55);
  }
  .empty {
    display: flex;
    align-items: center;
    gap: 6px;
    margin: 0;
    padding: 10px 14px;
    color: rgb(235 235 245 / 0.64);
    font: 500 13px/1.3 var(--font-sans);
  }
  .list {
    margin-top: 10px;
  }
  .stepper {
    display: flex;
    align-items: center;
    gap: 4px;
    padding: 3px;
    border-radius: 9px;
    background: rgb(255 255 255 / 0.08);
    font: 600 13px/1 var(--font-sans);
    font-variant-numeric: tabular-nums;
  }
  .stepper span {
    min-width: 50px;
    text-align: center;
  }
  .stepper button {
    display: grid;
    place-items: center;
    width: 28px;
    height: 26px;
    border: 0;
    border-radius: 7px;
    background: transparent;
    color: #fff;
    cursor: pointer;
  }
  .stepper button:hover:not(:disabled) {
    background: rgb(255 255 255 / 0.12);
  }
  .stepper .reset:disabled {
    opacity: 0.35;
    cursor: default;
  }
  .view :global(.spin) {
    animation: spin 0.9s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .row {
      transition: none;
    }
  }
</style>
