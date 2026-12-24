<script lang="ts">
  import ArrowLeftRight from '@lucide/svelte/icons/arrow-left-right';
  import ChevronDown from '@lucide/svelte/icons/chevron-down';
  import ChevronRight from '@lucide/svelte/icons/chevron-right';
  import Globe from '@lucide/svelte/icons/globe';
  import KeyRound from '@lucide/svelte/icons/key-round';
  import Monitor from '@lucide/svelte/icons/monitor';
  import { untrack } from 'svelte';
  import { fly } from 'svelte/transition';
  import { keys } from '$lib/keys/scopes.svelte';
  import { formatCombo } from '$lib/keys/combo';
  import { isMac } from '$lib/platform';
  import EngineSheet from './EngineSheet.svelte';
  import { AUTO, translation } from './store.svelte';
  import type { SubtitleCandidate as Candidate } from './types';

  /**
   * "Translate subtitles" over the player (`tr-d-player`): From ⇄ To, the three engines, the chosen engine's row
   * with Change, and Translate. It translates the subtitle you are using (or the one you pick), from where the
   * video is now. Ctrl+T (⌘T on macOS) opens it.
   */
  let {
    open = $bindable(false),
    candidates,
    embeddedOnly = false,
    busy = false,
    onstart,
  }: {
    open?: boolean;
    candidates: Candidate[];
    /** The only subtitles are inside the video file, which can't be translated yet. */
    embeddedOnly?: boolean;
    busy?: boolean;
    onstart: (a: { source: string; target: string; candidate: Candidate }) => void;
  } = $props();

  const s = $derived(translation.settings);
  let pickedId = $state('');
  let from = $state(AUTO);
  let to = $state('en');
  let sheetOpen = $state(false);

  const candidate = $derived(candidates.find((c) => c.id === pickedId) ?? candidates[0]);
  const trackLang = $derived(candidate?.lang ? candidate.lang.toLowerCase().split(/[-_]/)[0] : null);
  const knownLang = $derived(
    trackLang
      ? (translation.languages.find((l) => l.code === trackLang || l.code.startsWith(trackLang + '-'))
          ?.code ?? null)
      : null,
  );

  // Each time it opens: the saved languages (the track's own language for "Detect").
  $effect(() => {
    if (!open) return;
    untrack(() => {
      void translation.load().then(() => {
        from = translation.settings?.source ?? AUTO;
        to = translation.target;
      });
    });
  });

  $effect(() => {
    if (!open) return;
    return keys.push('player-translate', [{ combo: 'Escape', run: () => (open = false), inInputs: true }], {
      modal: true,
    });
  });

  const engine = $derived(translation.engine());
  const modes = [
    { value: 'online', label: 'Online' },
    { value: 'device', label: 'On device' },
    { value: 'key', label: 'My AI key' },
  ] as const;

  const source = $derived(from === AUTO && knownLang ? knownLang : from);
  const needsLanguage = $derived(s?.mode === 'device' && source === AUTO);
  const blocked = $derived(
    busy || !candidate || !translation.ready || needsLanguage || (source !== AUTO && source === to),
  );
  const why = $derived(
    !candidate
      ? embeddedOnly
        ? "These subtitles are inside the video file and can't be translated yet. Load a subtitle file or pick one under Online."
        : 'Pick a subtitle first (Audio & Subtitles).'
      : !translation.ready
        ? s?.mode === 'key'
          ? 'Add your key and pick a model first.'
          : ''
        : needsLanguage
          ? 'On device needs the original language: choose it in From.'
          : source !== AUTO && source === to
            ? 'The two languages are the same.'
            : '',
  );

  function swap() {
    if (from === AUTO) return;
    [from, to] = [to, from];
  }

  async function mode(v: string) {
    await translation.save({ mode: v });
  }

  function go() {
    if (blocked || !candidate) return;
    void translation.save({ source: from, target: to === translation.appTarget ? '' : to });
    onstart({ source, target: to, candidate });
    open = false;
  }
</script>

{#if open}
  <button class="scrim" aria-label="Close" tabindex="-1" onclick={() => (open = false)}></button>
  <div class="pop" role="dialog" aria-label="Translate subtitles" transition:fly={{ y: 10, duration: 140 }}>
    <header>
      <h2>Translate subtitles</h2>
      <kbd>{formatCombo('Mod+T', isMac)}</kbd>
    </header>

    {#if candidates.length > 1}
      <label class="source">
        <span>Subtitle</span>
        <select bind:value={pickedId} aria-label="Subtitle to translate">
          {#each candidates as c (c.id)}<option value={c.id}>{c.label}</option>{/each}
        </select>
      </label>
    {:else if candidate}
      <p class="source one">{candidate.label}</p>
    {/if}

    {#if s}
      <div class="langs">
        <label class="pill">
          <select bind:value={from} aria-label="From">
            <option value={AUTO}>{knownLang ? `Detect · ${translation.name(knownLang)}` : 'Detect'}</option>
            {#each translation.languages as l (l.code)}<option value={l.code}>{l.name}</option>{/each}
          </select>
          <ChevronDown size={14} />
        </label>
        <button class="swap" aria-label="Swap languages" disabled={from === AUTO} onclick={swap}>
          <ArrowLeftRight size={15} />
        </button>
        <label class="pill">
          <select bind:value={to} aria-label="To">
            {#each translation.languages as l (l.code)}<option value={l.code}>{l.name}</option>{/each}
          </select>
          <ChevronDown size={14} />
        </label>
      </div>

      <div class="seg" role="radiogroup" aria-label="Translate with">
        {#each modes as m (m.value)}
          <button
            role="radio"
            aria-checked={s.mode === m.value}
            class:on={s.mode === m.value}
            onclick={() => void mode(m.value)}
          >
            {m.label}
          </button>
        {/each}
      </div>

      <button class="engine" onclick={() => (sheetOpen = true)}>
        <span class="ico">
          {#if engine.icon === 'globe'}<Globe size={16} />{:else if engine.icon === 'lock'}<KeyRound
              size={16}
            />{:else}<Monitor size={16} />{/if}
        </span>
        <span class="txt">
          <strong>{engine.title}</strong>
          <small>{engine.detail}</small>
        </span>
        <span class="change">
          {translation.ready ? 'Change' : s.mode === 'key' ? 'Add a key' : 'Change'}
          <ChevronRight size={14} />
        </span>
      </button>

      {#if why}<p class="why" role="status">{why}</p>{/if}
      <button class="go" disabled={blocked} onclick={go}>{busy ? 'Translating…' : 'Translate'}</button>
    {/if}
  </div>
  <EngineSheet bind:open={sheetOpen} mode={s?.mode ?? 'online'} />
{/if}

<style>
  .scrim {
    position: absolute;
    inset: 0;
    z-index: 6;
    border: 0;
    background: transparent;
    cursor: default;
  }
  .pop {
    color-scheme: dark;
    position: absolute;
    right: 24px;
    bottom: 96px;
    z-index: 7;
    width: 400px;
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 18px;
    border-radius: 14px;
    background: rgb(32 31 40 / 0.97);
    border: 1px solid rgb(255 255 255 / 0.08);
    box-shadow: 0 20px 60px rgb(0 0 0 / 0.5);
    color: #fff;
    --accent: #ff375f;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
  }
  h2 {
    margin: 0;
    font: 700 15px/1.2 var(--font-sans);
  }
  kbd {
    font: 500 11px/1 var(--font-sans);
    color: rgb(255 255 255 / 0.55);
  }
  .source {
    display: flex;
    align-items: center;
    gap: 8px;
    margin: 0;
    font: 500 12.5px/1.2 var(--font-sans);
    color: rgb(255 255 255 / 0.6);
  }
  .source.one {
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .source select {
    flex: 1;
    min-width: 0;
  }
  select {
    appearance: none;
    background: transparent;
    border: 0;
    color: inherit;
    font: inherit;
    outline: none;
  }
  /* Windows and Linux draw the list themselves: dark like the sheet, with light text. */
  select option {
    background: rgb(32 31 40);
    color: #fff;
  }
  .langs {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .pill {
    position: relative;
    flex: 1;
    display: flex;
    align-items: center;
    justify-content: space-between;
    min-width: 0;
    padding: 9px 12px;
    border-radius: 10px;
    background: rgb(255 255 255 / 0.07);
    font: 600 13.5px/1.2 var(--font-sans);
  }
  .pill select {
    flex: 1;
    min-width: 0;
    font-weight: 600;
  }
  .swap {
    display: grid;
    place-items: center;
    width: 32px;
    height: 32px;
    flex: none;
    border: 0;
    border-radius: 50%;
    background: rgb(255 255 255 / 0.07);
    color: var(--accent);
    cursor: pointer;
  }
  .swap:disabled {
    opacity: 0.4;
    cursor: default;
  }
  .seg {
    display: flex;
    padding: 2px;
    border-radius: 9px;
    background: rgb(255 255 255 / 0.08);
  }
  .seg button {
    flex: 1;
    padding: 6px 4px;
    border: 0;
    border-radius: 7px;
    background: transparent;
    color: rgb(255 255 255 / 0.65);
    font: 600 12.5px/1.2 var(--font-sans);
    cursor: pointer;
  }
  .seg button.on {
    background: rgb(255 255 255 / 0.24);
    color: #fff;
  }
  .engine {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 12px;
    border: 0;
    border-radius: 11px;
    background: rgb(255 255 255 / 0.06);
    color: inherit;
    text-align: left;
    cursor: pointer;
  }
  .ico {
    display: grid;
    place-items: center;
    flex: none;
    width: 30px;
    height: 30px;
    border-radius: 8px;
    background: #3b82f6;
    color: #fff;
  }
  .txt {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .txt strong {
    font: 600 13.5px/1.2 var(--font-sans);
  }
  .txt small {
    font: 500 11.5px/1.2 var(--font-sans);
    color: rgb(255 255 255 / 0.6);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .change {
    display: flex;
    align-items: center;
    gap: 2px;
    font: 500 13px/1 var(--font-sans);
    color: rgb(255 255 255 / 0.65);
  }
  .why {
    margin: -2px 0 0;
    font: 500 12px/1.35 var(--font-sans);
    color: rgb(255 255 255 / 0.62);
  }
  .go {
    padding: 11px;
    border: 0;
    border-radius: 10px;
    background: var(--accent);
    color: #fff;
    font: 700 14px/1 var(--font-sans);
    cursor: pointer;
  }
  .go:disabled {
    opacity: 0.45;
    cursor: default;
  }
</style>
