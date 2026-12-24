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
  import EngineSheet from '../EngineSheet.svelte';
  import { goto } from '$app/navigation';
  import { AUTO, translation } from '../store.svelte';
  import { FONTS, fontStack } from './style';
  import type { MangaTranslation } from './pages.svelte';

  /**
   * "Translate pages" over the reader (iOS board `tr-i-manga`): From ⇄ To, the three engines, the engine's row, the
   * Pictures options (reading quality, lettering font, size, ink, weight, letter case, blur) and the actions:
   * translate the chapter, show the original, retranslate the page or the chapter.
   */
  let {
    open = $bindable(false),
    mt,
    pageSrc,
  }: { open?: boolean; mt: MangaTranslation; pageSrc: string | null } = $props();

  const s = $derived(translation.settings);
  let from = $state(AUTO);
  let to = $state('en');
  let sheetOpen = $state(false);
  let progress = $state<number | null>(null);

  $effect(() => {
    if (!open) return;
    untrack(() => {
      void translation.load().then(() => {
        from = translation.settings?.source ?? AUTO;
        to = translation.target;
      });
      void mt.refreshSets();
    });
  });
  $effect(() => {
    if (!open) return;
    return keys.push('reader-translate', [{ combo: 'Escape', run: () => (open = false), inInputs: true }], {
      modal: true,
    });
  });

  const engine = $derived(translation.engine());
  const modes = [
    { value: 'online', label: 'Online' },
    { value: 'device', label: 'On device' },
    { value: 'key', label: 'My AI key' },
  ] as const;
  const need = $derived(mt.failedPage?.needs ?? null);
  const blocked = $derived(!translation.ready || (from !== AUTO && from === to));
  const why = $derived(
    !translation.ready
      ? s?.mode === 'key'
        ? 'Add your key and pick a model first.'
        : ''
      : from !== AUTO && from === to
        ? 'The two languages are the same.'
        : '',
  );

  function swap() {
    if (from !== AUTO) [from, to] = [to, from];
  }
  async function saveLanguages() {
    await translation.save({ source: from, target: to === translation.appTarget ? '' : to });
  }
  async function go(scope: 'page' | 'chapter') {
    if (blocked) return;
    await saveLanguages();
    await mt.start('translated', scope);
    open = false;
  }
  const fontName = $derived(
    FONTS.find((f) => f.id === (s?.mangaFont ?? ''))?.name ?? s?.mangaFont ?? 'Comic',
  );
  const summary = $derived(
    [
      fontName,
      ({ 0: 'like the original', 14: 'small', 18: 'medium', 24: 'large' } as const)[mt.style.fixed],
      mt.style.colors === 'plain' ? 'black and white' : 'page colours',
    ].join(' · '),
  );
  async function download() {
    if (!need) return;
    progress = 0;
    try {
      await mt.downloadData(need, (f) => (progress = f));
    } finally {
      progress = null;
    }
  }
  const save = (patch: Record<string, unknown>) => void translation.save(patch);
</script>

{#if open}
  <button class="scrim" aria-label="Close" tabindex="-1" onclick={() => (open = false)}></button>
  <div class="pop" role="dialog" aria-label="Translate pages" transition:fly={{ y: 10, duration: 140 }}>
    <header>
      <h2>Translate pages</h2>
      <kbd>{formatCombo('Mod+T', isMac)}</kbd>
    </header>

    {#if s}
      <div class="langs">
        <label class="pill">
          <select bind:value={from} aria-label="From" onchange={saveLanguages}>
            <option value={AUTO}>Detect</option>
            {#each translation.languages as l (l.code)}<option value={l.code}>{l.name}</option>{/each}
          </select>
          <ChevronDown size={14} />
        </label>
        <button class="swap" aria-label="Swap languages" disabled={from === AUTO} onclick={swap}>
          <ArrowLeftRight size={15} />
        </button>
        <label class="pill">
          <select bind:value={to} aria-label="To" onchange={saveLanguages}>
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
            onclick={() => save({ mode: m.value })}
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

      <button
        class="engine"
        onclick={() => {
          open = false;
          void goto('/settings/translation');
        }}
      >
        <span class="tile" style:font-family={fontStack(s.mangaFont ?? '')}>Aa</span>
        <span class="txt">
          <strong>Lettering</strong>
          <small>{summary}</small>
        </span>
        <span class="change">Options <ChevronRight size={14} /></span>
      </button>

      <p class="head">Pictures</p>
      <div class="group">
        <div class="row">
          <span>Reading quality</span>
          <div class="seg" role="radiogroup" aria-label="Reading quality">
            {#each [['fast', 'Fast'], ['accurate', 'Best']] as [v, label] (v)}
              <button
                role="radio"
                aria-checked={s.mangaOcr === v}
                class:on={s.mangaOcr === v}
                onclick={() => save({ mangaOcr: v })}
              >
                {label}
              </button>
            {/each}
          </div>
        </div>
        <div class="row">
          <span>Lettering font</span>
          <input
            type="text"
            aria-label="Lettering font"
            placeholder="Comic Neue"
            value={s.mangaFont}
            onchange={(e) => save({ mangaFont: e.currentTarget.value })}
          />
        </div>
        <div class="row">
          <span>Size</span>
          <input
            type="range"
            min="0.7"
            max="1.4"
            step="0.05"
            aria-label="Lettering size"
            value={mt.style.size}
            oninput={(e) => mt.setStyle({ size: +e.currentTarget.value })}
          />
        </div>
        <div class="row">
          <span>Ink</span>
          <div class="seg" role="radiogroup" aria-label="Ink">
            {#each [['auto', 'Auto'], ['black', 'Black'], ['white', 'White']] as [v, label] (v)}
              <button
                role="radio"
                aria-checked={mt.style.ink === v}
                class:on={mt.style.ink === v}
                onclick={() => mt.setStyle({ ink: v as 'auto' | 'black' | 'white' })}
              >
                {label}
              </button>
            {/each}
          </div>
        </div>
        <div class="row">
          <span>Weight</span>
          <div class="seg" role="radiogroup" aria-label="Weight">
            {#each [[400, 'Regular'], [600, 'Semibold'], [700, 'Bold']] as [v, label] (v)}
              <button
                role="radio"
                aria-checked={mt.style.weight === v}
                class:on={mt.style.weight === v}
                onclick={() => mt.setStyle({ weight: v as 400 | 600 | 700 })}
              >
                {label}
              </button>
            {/each}
          </div>
        </div>
        <div class="row">
          <span>Letter case</span>
          <div class="seg" role="radiogroup" aria-label="Letter case">
            {#each [['auto', 'Auto'], ['upper', 'ABC'], ['normal', 'Abc']] as [v, label] (v)}
              <button
                role="radio"
                aria-checked={s.mangaTextCase === v}
                class:on={s.mangaTextCase === v}
                onclick={() => save({ mangaTextCase: v })}
              >
                {label}
              </button>
            {/each}
          </div>
        </div>
        <label class="row">
          <span>Blur until translated</span>
          <input
            type="checkbox"
            checked={mt.style.blur}
            onchange={(e) => mt.setStyle({ blur: e.currentTarget.checked })}
          />
        </label>
      </div>

      {#if need}
        <div class="need" role="status">
          <span>
            Reading {need.kind === 'set' ? need.title.split(' and ')[0] : 'text'} on pages needs a one-time download
            ({Math.round(need.bytes / 1_000_000)} MB). It runs on this computer afterwards.
          </span>
          {#if progress !== null}
            <progress value={progress} max="1"></progress>
          {:else}
            <button onclick={() => void download()}>Download</button>
          {/if}
        </div>
      {/if}
      {#if why}<p class="why" role="status">{why}</p>{/if}

      <div class="actions">
        {#if mt.active}
          <button onclick={() => mt.setShow(mt.show === 'original' ? 'translated' : 'original')}>
            {mt.show === 'original' ? 'Show translation' : 'Show original'}
          </button>
          <button
            disabled={!pageSrc}
            onclick={() => {
              if (pageSrc) void mt.retranslatePage(pageSrc);
              open = false;
            }}
          >
            Retranslate page
          </button>
        {:else}
          <button class="go" disabled={blocked} onclick={() => void go('page')}>This page</button>
          <button class="go" disabled={blocked} onclick={() => void go('chapter')}>Whole chapter</button>
        {/if}
      </div>
      {#if mt.active}
        <div class="actions">
          <button
            onclick={() => {
              void mt.retranslateChapter();
              open = false;
            }}
          >
            Retranslate chapter
          </button>
          <button
            onclick={() => {
              mt.stop();
              open = false;
            }}
          >
            Stop translating
          </button>
        </div>
      {/if}
    {/if}
  </div>
  <EngineSheet bind:open={sheetOpen} mode={s?.mode ?? 'online'} />
{/if}

<style>
  .tile {
    display: grid;
    place-items: center;
    flex: none;
    width: 30px;
    height: 30px;
    border-radius: 8px;
    background: #e6dccb;
    color: #111;
    font-size: 15px;
    font-weight: 800;
  }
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
    bottom: 72px;
    z-index: 7;
    width: 400px;
    max-height: calc(100% - 100px);
    overflow-y: auto;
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

  .group {
    display: flex;
    flex-direction: column;
    border-radius: 11px;
    background: rgb(255 255 255 / 0.06);
  }
  .row {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 9px 12px;
    font: 500 13px/1.2 var(--font-sans);
  }
  .row + .row {
    border-top: 1px solid rgb(255 255 255 / 0.06);
  }
  .row .seg {
    min-width: 170px;
  }
  .row input[type='range'] {
    width: 150px;
    accent-color: var(--accent);
  }
  .row input[type='text'] {
    width: 160px;
    padding: 5px 8px;
    border: 0;
    border-radius: 7px;
    background: rgb(255 255 255 / 0.08);
    color: inherit;
    font: inherit;
  }
  .row input[type='checkbox'] {
    accent-color: var(--accent);
    width: 16px;
    height: 16px;
  }
  .head {
    margin: 4px 2px -4px;
    font: 600 11.5px/1 var(--font-sans);
    letter-spacing: 0.04em;
    text-transform: uppercase;
    color: rgb(255 255 255 / 0.5);
  }
  .actions {
    display: flex;
    gap: 8px;
  }
  .actions button {
    flex: 1;
    padding: 10px;
    border: 0;
    border-radius: 10px;
    background: rgb(255 255 255 / 0.1);
    color: #fff;
    font: 600 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .actions button.go {
    background: var(--accent);
  }
  .need {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 10px 12px;
    border-radius: 11px;
    background: rgb(255 159 10 / 0.14);
    font: 500 12.5px/1.35 var(--font-sans);
  }
  .need button {
    align-self: flex-start;
    padding: 7px 12px;
    border: 0;
    border-radius: 8px;
    background: var(--accent);
    color: #fff;
    font: 600 12.5px/1 var(--font-sans);
    cursor: pointer;
  }
  progress {
    width: 100%;
    accent-color: var(--accent);
  }
</style>
