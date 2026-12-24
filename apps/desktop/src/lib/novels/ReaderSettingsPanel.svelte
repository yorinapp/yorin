<script lang="ts">
  import { onMount } from 'svelte';
  import { fly } from 'svelte/transition';
  import { api } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Slider from '$lib/ds/components/Slider.svelte';
  import TextField from '$lib/ds/components/TextField.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import { errorText } from '$lib/api';
  import { settings } from '$lib/settings/settings.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { DEFAULT_SETTINGS, fontStack } from './readerModel';
  import { fontFacesFor, resetCustomFont, type VoiceInfo } from './frame';
  import { novelsApi } from './index';
  import {
    cycleCell,
    presetCells,
    sampleOf,
    statusChoices,
    tapLabels,
    tapPresets,
    turnKinds,
  } from './turning';
  import {
    MAX_PROFILES,
    addProfile,
    applyNovelPrefs,
    contrastRatio,
    effectiveTheme,
    ensureContrast,
    lowContrast,
    novelFonts,
    novelRanges,
    novelThemes,
    profilePatch,
    sectionDefaults,
    themeColours,
    type NovelFont,
    type NovelPrefs,
    type NovelSection,
    type NovelTheme,
  } from './prefs';

  /**
   * The reader's `Aa` sheet (a side panel on desktop): a live preview line, then Text, Page, Colours, Content,
   * Reading and Profiles (the order every app uses). Saved globally in the desktop settings (`novels`, the same keys
   * as a backup's `novels.*`). "Reset this section" puts a section back to its defaults.
   */
  let { onclose, voices = [] }: { onclose: () => void; voices?: VoiceInfo[] } = $props();

  let root = $state<HTMLElement>();
  // Focus moves into the panel on open and back to what opened it on close (keyboard users keep their place).
  onMount(() => {
    const from = document.activeElement as HTMLElement | null;
    root?.focus({ preventScroll: true });
    return () => {
      if (from && from !== document.body && from.isConnected) from.focus({ preventScroll: true });
    };
  });

  type Tab = NovelSection | 'profiles';
  const tabs: { id: Tab; label: string }[] = [
    { id: 'text', label: 'Text' },
    { id: 'page', label: 'Page' },
    { id: 'turning', label: 'Turning' },
    { id: 'status', label: 'Status' },
    { id: 'colours', label: 'Colours' },
    { id: 'content', label: 'Content' },
    { id: 'reading', label: 'Reading' },
    { id: 'profiles', label: 'Profiles' },
  ];
  let tab = $state<Tab>('text');
  let tabEls: HTMLButtonElement[] = $state([]);

  const prefs = $derived(settings.value.novels);
  const dark = $derived(settings.scheme === 'dark');
  const set = (patch: Partial<NovelPrefs>) => settings.set('novels', applyNovelPrefs(prefs, patch));
  const shown = $derived(effectiveTheme(prefs, dark));

  type SlotKey =
    'headerLeft' | 'headerCentre' | 'headerRight' | 'footerLeft' | 'footerCentre' | 'footerRight';
  const cells = $derived(presetCells(prefs.tapZones, prefs.tapGrid));

  type NumKey = { [K in keyof NovelPrefs]: NovelPrefs[K] extends number ? K : never }[keyof NovelPrefs];
  const step = (key: NumKey, d: number, lo: number, hi: number) =>
    set({ [key]: Math.min(hi, Math.max(lo, prefs[key] + d)) });

  function onTabKey(e: KeyboardEvent, i: number) {
    const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    const n = (i + d + tabs.length) % tabs.length;
    tab = tabs[n]!.id;
    tabEls[n]?.focus();
  }

  // ── Preview ──────────────────────────────────────────────────────────────────────────────────
  const look = $derived(themeColours(prefs, shown));
  const previewStyle = $derived(
    [
      `font-family:${fontStack({ ...DEFAULT_SETTINGS, ...prefs })}`,
      `font-size:${prefs.fontSize}px`,
      `font-weight:${prefs.fontWeight}`,
      `line-height:${prefs.lineSpacing}`,
      `letter-spacing:${prefs.letterSpacing}em`,
      `word-spacing:${prefs.wordSpacing}em`,
      `text-indent:${prefs.paragraphIndent}em`,
      `text-align:${prefs.align === 'start' ? 'start' : 'justify'}`,
      `hyphens:${prefs.hyphenate ? 'auto' : 'manual'}`,
      `background:${look.bg}`,
      `color:${look.fg}`,
    ].join(';'),
  );

  const loadedFaces: Record<string, true> = {};
  $effect(() => {
    const font = prefs.font;
    const name = prefs.customFontName;
    void fontFacesFor(font, name).then((list) => {
      for (const f of list) {
        const key = `${f.family}|${f.weight}|${f.style}|${f.url.length}`;
        if (loadedFaces[key] || typeof FontFace === 'undefined') continue;
        loadedFaces[key] = true;
        const face = new FontFace(f.family, `url("${f.url}")`, { weight: f.weight, style: f.style });
        void face.load().then(
          (loaded) => document.fonts.add(loaded),
          () => delete loadedFaces[key],
        );
      }
    });
  });

  // ── Fonts ────────────────────────────────────────────────────────────────────────────────────
  const fontOptions = $derived(
    novelFonts.map((f) =>
      f.id === 'custom' && prefs.customFontName ? { ...f, name: prefs.customFontName } : f,
    ),
  );

  async function importFont() {
    try {
      const path = await api.pickFile('Choose a font', ['ttf', 'otf', 'woff', 'woff2']);
      if (!path) return;
      const family = await novelsApi.importFont(path);
      resetCustomFont();
      set({ font: 'custom', customFontName: family });
    } catch (e) {
      ui.toast({ title: 'That font could not be added', detail: errorText(e), tone: 'danger' });
    }
  }

  async function removeFont() {
    try {
      await novelsApi.clearFont();
    } catch (e) {
      ui.toast({ title: 'The font could not be removed', detail: errorText(e), tone: 'danger' });
      return;
    }
    resetCustomFont();
    set({ font: 'newsreader', customFontName: '' });
  }

  function pickFont(v: string) {
    if (v === 'custom' && !prefs.customFontName) void importFont();
    else set({ font: v as NovelFont });
  }

  // ── Colours ──────────────────────────────────────────────────────────────────────────────────
  const themeChoices: { id: NovelTheme; name: string; bg: string; ink: string }[] = $derived([
    ...novelThemes,
    { id: 'custom', name: 'Custom', ...(({ bg, fg }) => ({ bg, ink: fg }))(themeColours(prefs, 'custom')) },
  ]);
  const colours = $derived([
    { key: 'customBg' as const, label: 'Background' },
    { key: 'customFg' as const, label: 'Text' },
    { key: 'customLink' as const, label: 'Links' },
  ]);
  const ratio = (fg: string) => contrastRatio(fg, prefs.customBg);

  // ── Profiles ─────────────────────────────────────────────────────────────────────────────────
  let profileName = $state('');
  const nameTaken = $derived(
    prefs.profiles.some((p) => p.name.toLowerCase() === profileName.trim().toLowerCase()),
  );
  function saveProfile() {
    const list = addProfile(prefs, profileName);
    if (!list) return;
    settings.set('novels', { ...prefs, profiles: list });
    profileName = '';
  }
  const removeProfile = (name: string) =>
    settings.set('novels', { ...prefs, profiles: prefs.profiles.filter((p) => p.name !== name) });

  const reset = (section: NovelSection) => set(sectionDefaults(section));
  const em = (v: number) => `${v.toFixed(2)} em`;
</script>

{#snippet slider(
  label: string,
  key: NumKey,
  min: number,
  max: number,
  stepBy: number,
  format: (v: number) => string,
)}
  <div class="line stack">
    <span>{label}</span>
    <Slider
      {label}
      {min}
      {max}
      step={stepBy}
      value={prefs[key]}
      {format}
      onchange={(v) => set({ [key]: v })}
    />
  </div>
{/snippet}

{#snippet stepper(
  label: string,
  key: NumKey,
  min: number,
  max: number,
  by: number,
  format: (v: number) => string,
)}
  <div class="line">
    <span>{label}</span>
    <div class="size">
      <IconButton
        icon="minus"
        label="{label}: less"
        size="sm"
        variant="filled"
        disabled={prefs[key] <= min}
        onclick={() => step(key, -by, min, max)}
      />
      <output class="tabular val" aria-live="polite">{format(prefs[key])}</output>
      <IconButton
        icon="plus"
        label="{label}: more"
        size="sm"
        variant="filled"
        disabled={prefs[key] >= max}
        onclick={() => step(key, by, min, max)}
      />
    </div>
  </div>
{/snippet}

{#snippet toggle(label: string, key: keyof NovelPrefs, hint?: string)}
  <div class="line">
    <span class="grow">
      {label}
      {#if hint}<small>{hint}</small>{/if}
    </span>
    <Toggle {label} checked={prefs[key] as boolean} onchange={(v) => set({ [key]: v })} />
  </div>
{/snippet}

{#snippet resetButton(section: NovelSection)}
  <div class="reset">
    <Button variant="ghost" size="sm" icon="retry" onclick={() => reset(section)}>Reset this section</Button>
  </div>
{/snippet}

<!-- Only Escape is handled here, to close the panel from a field. -->
<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
<aside
  bind:this={root}
  tabindex="-1"
  class="panel"
  onkeydown={(e) => {
    // Esc closes the panel even from a text field (the reader's own Esc, which toggles the bars, must not also run).
    if (e.key === 'Escape') {
      e.stopPropagation();
      onclose();
    }
  }}
  aria-label="Reading settings"
  transition:fly={{ x: 24, duration: reducedMotion() ? 0 : 200 }}
>
  <header>
    <h2 class="t-headline">Reader settings</h2>
    <IconButton icon="close" label="Close" size="sm" onclick={onclose} />
  </header>

  <div class="preview" style={previewStyle} role="img" aria-label="Preview of the reading settings">
    <p class="pk">Chapter 5</p>
    <h3>A Letter</h3>
    <p class="body-p" class:dc={prefs.dropCap !== 'off'}>
      The lamplighter walked the quiet street, and one by one the windows answered him with light. There was a
      letter on the table, folded twice and left for him to find.
    </p>
    <p class="orn" aria-hidden="true">⁂</p>
    <p class="body-p">Later, the sea was calm and grey, and the harbour was quiet.</p>
  </div>

  <div class="tabs" role="tablist" aria-label="Reading settings sections">
    {#each tabs as t, i (t.id)}
      <button
        bind:this={tabEls[i]}
        type="button"
        role="tab"
        id="rs-tab-{t.id}"
        aria-selected={tab === t.id}
        aria-controls="rs-panel"
        tabindex={tab === t.id ? 0 : -1}
        onclick={() => (tab = t.id)}
        onkeydown={(e) => onTabKey(e, i)}
      >
        {t.label}
      </button>
    {/each}
  </div>

  <div class="body" role="tabpanel" id="rs-panel" aria-labelledby="rs-tab-{tab}">
    {#if tab === 'text'}
      <section>
        <div class="line">
          <label for="novel-font">Font</label>
          <select id="novel-font" value={prefs.font} onchange={(e) => pickFont(e.currentTarget.value)}>
            {#each fontOptions as f (f.id)}<option value={f.id}>{f.name}</option>{/each}
          </select>
        </div>
        <div class="line">
          <span class="grow">
            My font
            <small>
              {prefs.customFontName || 'TTF, OTF, WOFF or WOFF2; kept on this computer, not in backups'}
            </small>
          </span>
          <div class="acts">
            <Button variant="secondary" size="sm" icon="upload" onclick={() => void importFont()}>
              {prefs.customFontName ? 'Replace' : 'Import'}
            </Button>
            {#if prefs.customFontName}
              <IconButton icon="trash" label="Remove my font" size="sm" onclick={() => void removeFont()} />
            {/if}
          </div>
        </div>
        {@render stepper(
          'Size',
          'fontSize',
          novelRanges.fontSize[0],
          novelRanges.fontSize[1],
          1,
          (v) => `${v} px`,
        )}
        {@render slider(
          'Weight',
          'fontWeight',
          novelRanges.fontWeight[0],
          novelRanges.fontWeight[1],
          100,
          (v) => String(v),
        )}
        {@render slider(
          'Line spacing',
          'lineSpacing',
          novelRanges.lineSpacing[0],
          novelRanges.lineSpacing[1],
          0.05,
          (v) => v.toFixed(2),
        )}
        {@render slider(
          'Paragraph spacing',
          'paragraphSpacing',
          novelRanges.paragraphSpacing[0],
          novelRanges.paragraphSpacing[1],
          0.1,
          (v) => `${v.toFixed(1)} em`,
        )}
        {@render slider(
          'Paragraph indent',
          'paragraphIndent',
          novelRanges.paragraphIndent[0],
          novelRanges.paragraphIndent[1],
          0.1,
          (v) => `${v.toFixed(1)} em`,
        )}
        {@render slider(
          'Letter spacing',
          'letterSpacing',
          novelRanges.letterSpacing[0],
          novelRanges.letterSpacing[1],
          0.01,
          em,
        )}
        {@render slider(
          'Word spacing',
          'wordSpacing',
          novelRanges.wordSpacing[0],
          novelRanges.wordSpacing[1],
          0.01,
          em,
        )}
        <div class="line">
          <span>Alignment</span>
          <Segmented
            label="Alignment"
            size="sm"
            accent="var(--mode-accent)"
            options={[
              { value: 'auto', label: 'Auto' },
              { value: 'start', label: 'Left' },
              { value: 'justify', label: 'Justified' },
            ]}
            value={prefs.align}
            onchange={(v) => set({ align: v })}
          />
        </div>
        {@render toggle('Hyphenate', 'hyphenate')}
        {@render resetButton('text')}
      </section>
    {:else if tab === 'page'}
      <section>
        {@render slider(
          'Side margins',
          'marginH',
          novelRanges.marginH[0],
          novelRanges.marginH[1],
          4,
          (v) => `${v} px`,
        )}
        {@render slider(
          'Top and bottom margins',
          'marginV',
          novelRanges.marginV[0],
          novelRanges.marginV[1],
          4,
          (v) => `${v} px`,
        )}
        <div class="line">
          <span class="grow">
            Line length
            <small>Characters per line; None fills the window</small>
          </span>
          <div class="size">
            <IconButton
              icon="minus"
              label="Line length: shorter"
              size="sm"
              variant="filled"
              disabled={prefs.maxWidth === novelRanges.maxWidth[0]}
              onclick={() =>
                set({ maxWidth: prefs.maxWidth === 0 ? novelRanges.maxWidth[1] : prefs.maxWidth - 5 })}
            />
            <output class="tabular val wide" aria-live="polite">
              {prefs.maxWidth === 0 ? 'None' : prefs.maxWidth}
            </output>
            <IconButton
              icon="plus"
              label="Line length: longer"
              size="sm"
              variant="filled"
              disabled={prefs.maxWidth === 0}
              onclick={() =>
                set({ maxWidth: prefs.maxWidth >= novelRanges.maxWidth[1] ? 0 : prefs.maxWidth + 5 })}
            />
          </div>
        </div>
        <div class="line">
          <span>Layout</span>
          <Segmented
            label="Layout"
            size="sm"
            accent="var(--mode-accent)"
            options={[
              { value: 'paged', label: 'Paged' },
              { value: 'scroll', label: 'Scroll' },
            ]}
            value={prefs.mode}
            onchange={(v) => set({ mode: v })}
          />
        </div>
        {#if prefs.mode === 'paged'}
          <div class="line">
            <span>Columns</span>
            <Segmented
              label="Columns"
              size="sm"
              accent="var(--mode-accent)"
              options={[
                { value: '1', label: '1' },
                { value: '2', label: '2' },
                { value: 'auto', label: 'Auto' },
              ]}
              value={prefs.columns}
              onchange={(v) => set({ columns: v })}
            />
          </div>
        {/if}
        {@render resetButton('page')}
      </section>
    {:else if tab === 'turning'}
      <section>
        <div class="line stack">
          <span>Page turn</span>
          <div class="chips" role="radiogroup" aria-label="Page turn animation">
            {#each turnKinds as k (k.id)}
              <button
                type="button"
                role="radio"
                aria-checked={prefs.pageTurn === k.id}
                class="chip"
                class:on={prefs.pageTurn === k.id}
                onclick={() => set({ pageTurn: k.id })}
              >
                {k.label}
              </button>
            {/each}
          </div>
          <div
            class="turnprev"
            data-kind={prefs.pageTurn}
            data-speed={prefs.pageTurnSpeed}
            data-still={reducedMotion() ? '' : undefined}
            aria-hidden="true"
          >
            <span class="pg under"></span>
            <span class="pg over"></span>
          </div>
        </div>
        <div class="line">
          <span>Speed</span>
          <Segmented
            label="Turn speed"
            size="sm"
            accent="var(--mode-accent)"
            options={[
              { value: 'fast', label: 'Fast' },
              { value: 'normal', label: 'Normal' },
              { value: 'slow', label: 'Slow' },
            ]}
            value={prefs.pageTurnSpeed}
            onchange={(v) => set({ pageTurnSpeed: v })}
          />
        </div>
        <p class="hint">
          Scroll mode and reduced motion turn without an animation. Curl falls back to slide without 3D.
        </p>
        <div class="line stack">
          <span>Tap zones</span>
          <div class="chips" role="radiogroup" aria-label="Tap zones">
            {#each tapPresets as z (z.id)}
              <button
                type="button"
                role="radio"
                aria-checked={prefs.tapZones === z.id}
                class="chip"
                class:on={prefs.tapZones === z.id}
                onclick={() => set({ tapZones: z.id })}
              >
                {z.label}
              </button>
            {/each}
          </div>
          <div class="zones" role="group" aria-label="What a tap does, by place on the page">
            {#each cells as a, i (i)}
              <button
                type="button"
                class="cell"
                data-a={a}
                title="Click to change"
                aria-label="Row {Math.floor(i / 3) + 1}, column {(i % 3) + 1}: {tapLabels[a]}"
                onclick={() => set({ tapZones: 'grid', tapGrid: cycleCell(cells, i) })}
              >
                {tapLabels[a]}
              </button>
            {/each}
          </div>
          <small>Click a cell to change what it does; the menu cell shows or hides the bars.</small>
        </div>
        {@render toggle('Swap left and right taps', 'invertTaps')}
        {@render resetButton('turning')}
      </section>
    {:else if tab === 'status'}
      <section>
        {@render toggle('Header', 'showHeader', 'Along the top of the page')}
        {@render toggle('Footer', 'showFooter', 'Along the bottom of the page')}
        <div class="miniPage" style={previewStyle} role="img" aria-label="Preview of the header and footer">
          <div class="bar" class:off={!prefs.showHeader}>
            <span>{sampleOf(prefs.headerLeft)}</span><span>{sampleOf(prefs.headerCentre)}</span><span>
              {sampleOf(prefs.headerRight)}
            </span>
          </div>
          <p class="lines"><i></i><i></i><i></i><i></i></p>
          <div class="bar" class:off={!prefs.showFooter}>
            <span>{sampleOf(prefs.footerLeft)}</span><span>{sampleOf(prefs.footerCentre)}</span><span>
              {sampleOf(prefs.footerRight)}
            </span>
          </div>
        </div>
        {#each [{ bar: 'header', title: 'Header' }, { bar: 'footer', title: 'Footer' }] as g (g.bar)}
          <fieldset class="slots">
            <legend>{g.title}</legend>
            {#each [{ k: 'Left', at: 'Left' }, { k: 'Centre', at: 'Centre' }, { k: 'Right', at: 'Right' }] as c (c.k)}
              {@const key = `${g.bar}${c.k}` as SlotKey}
              <div class="line">
                <label for="rs-{key}">{c.at}</label>
                <select
                  id="rs-{key}"
                  value={prefs[key]}
                  onchange={(e) => set({ [key]: e.currentTarget.value })}
                >
                  {#each statusChoices as o (o.id)}<option value={o.id}>{o.label}</option>{/each}
                </select>
              </div>
            {/each}
          </fieldset>
        {/each}
        <p class="hint">
          Page numbers of a book are estimated from your font, size and margins. Scroll mode shows the same
          bars quietly over the text.
        </p>
        {@render resetButton('status')}
      </section>
    {:else if tab === 'colours'}
      <section>
        <div class="themes" role="radiogroup" aria-label="Theme">
          {#each themeChoices as t (t.id)}
            <button
              type="button"
              role="radio"
              aria-checked={shown === t.id}
              aria-label={t.name}
              class="theme"
              class:on={shown === t.id}
              style:--bg={t.bg}
              style:--ink={t.ink}
              disabled={prefs.followSystem}
              onclick={() => set({ theme: t.id })}
            >
              <span class="aa">Aa</span>
              <span class="nm">{t.name}</span>
            </button>
          {/each}
        </div>
        {@render toggle('Follow system light/dark', 'followSystem')}
        {#if prefs.followSystem}
          {#each [{ key: 'dayTheme', label: 'Light appearance' }, { key: 'nightTheme', label: 'Dark appearance' }] as d (d.key)}
            <div class="line">
              <label for="rs-{d.key}">{d.label}</label>
              <select
                id="rs-{d.key}"
                value={prefs[d.key as 'dayTheme' | 'nightTheme']}
                onchange={(e) => set({ [d.key]: e.currentTarget.value })}
              >
                {#each themeChoices as t (t.id)}<option value={t.id}>{t.name}</option>{/each}
              </select>
            </div>
          {/each}
        {/if}
        <h3 class="t-overline">Custom colours</h3>
        {#each colours as c (c.key)}
          <div class="line">
            <label for="rs-{c.key}">{c.label}</label>
            <span class="swatch">
              <output class="tabular hex">{prefs[c.key]}</output>
              <input
                id="rs-{c.key}"
                type="color"
                value={prefs[c.key].toLowerCase()}
                oninput={(e) => set({ [c.key]: e.currentTarget.value })}
              />
            </span>
          </div>
          {#if c.key !== 'customBg' && lowContrast(prefs[c.key], prefs.customBg)}
            <p class="warn" role="status">
              <Icon name="alert" size={14} />
              <span>
                {c.label} is {ratio(prefs[c.key]).toFixed(1)}:1 against the background; the reader shows
                {ensureContrast(prefs[c.key], prefs.customBg)} to keep it at 4.5:1.
              </span>
            </p>
          {/if}
        {/each}
        {@render slider('Dim', 'dim', novelRanges.dim[0], novelRanges.dim[1], 1, (v) => `${v}%`)}
        {@render resetButton('colours')}
      </section>
    {:else if tab === 'content'}
      <section>
        <div class="line">
          <span>Images</span>
          <Segmented
            label="Images"
            size="sm"
            accent="var(--mode-accent)"
            options={[
              { value: 'show', label: 'Show' },
              { value: 'hide', label: 'Hide' },
            ]}
            value={prefs.images}
            onchange={(v) => set({ images: v })}
          />
        </div>
        {@render toggle(
          'Book’s own styles',
          'publisherStyles',
          'EPUB books; off uses Yorin’s typography only',
        )}
        {@render toggle('Chapter title', 'chapterTitle', 'At the top of each chapter')}
        <div class="line">
          <span class="grow">
            Drop cap
            <small>Large first letter and small capitals; Auto is on for books, off for web novels</small>
          </span>
          <Segmented
            label="Drop cap"
            size="sm"
            accent="var(--mode-accent)"
            options={[
              { value: 'auto', label: 'Auto' },
              { value: 'on', label: 'On' },
              { value: 'off', label: 'Off' },
            ]}
            value={prefs.dropCap}
            onchange={(v) => set({ dropCap: v })}
          />
        </div>
        <div class="line">
          <span class="grow">
            Smart quotes
            <small>Curly quotes, dashes and ellipses; Auto is on for books, off for web novels</small>
          </span>
          <Segmented
            label="Smart quotes"
            size="sm"
            accent="var(--mode-accent)"
            options={[
              { value: 'auto', label: 'Auto' },
              { value: 'on', label: 'On' },
              { value: 'off', label: 'Off' },
            ]}
            value={prefs.smartQuotes}
            onchange={(v) => set({ smartQuotes: v })}
          />
        </div>
        {@render resetButton('content')}
      </section>
    {:else if tab === 'reading'}
      <section>
        <div class="line stack">
          <span>Status line</span>
          <Segmented
            label="Status line"
            size="sm"
            accent="var(--mode-accent)"
            options={[
              { value: 'none', label: 'None' },
              { value: 'percent', label: 'Percent' },
              { value: 'page', label: 'Page' },
              { value: 'timeLeft', label: 'Time left' },
            ]}
            value={prefs.status}
            onchange={(v) => set({ status: v })}
          />
        </div>
        {@render toggle('Clock', 'clock')}
        {@render toggle('Chapter title bar', 'header')}
        {@render slider(
          'Auto-scroll speed',
          'autoScroll',
          novelRanges.autoScroll[0],
          novelRanges.autoScroll[1],
          1,
          (v) => (v === 0 ? 'Off' : String(v)),
        )}
        {@render stepper(
          'Seconds per page',
          'autoPageSeconds',
          novelRanges.autoPageSeconds[0],
          novelRanges.autoPageSeconds[1],
          5,
          (v) => `${v} s`,
        )}
        <h3 class="t-overline">Read aloud</h3>
        {@render slider(
          'Speech speed',
          'ttsRate',
          novelRanges.ttsRate[0],
          novelRanges.ttsRate[1],
          0.05,
          (v) => `${v.toFixed(2)}×`,
        )}
        <div class="line">
          <label for="rs-voice">Voice</label>
          <select
            id="rs-voice"
            value={prefs.ttsVoice}
            onchange={(e) => set({ ttsVoice: e.currentTarget.value })}
          >
            <option value="">System default</option>
            {#each voices as v (v.id)}<option value={v.id}>{v.name} ({v.lang})</option>{/each}
            {#if prefs.ttsVoice && !voices.some((v) => v.id === prefs.ttsVoice)}
              <option value={prefs.ttsVoice}>{prefs.ttsVoice}</option>
            {/if}
          </select>
        </div>
        {@render resetButton('reading')}
      </section>
    {:else}
      <section>
        <p class="hint">
          A profile keeps every setting in the other sections. Apply one in a tap; up to {MAX_PROFILES}.
        </p>
        {#if prefs.profiles.length}
          <ul class="profiles">
            {#each prefs.profiles as p (p.name)}
              <li>
                <button
                  type="button"
                  class="apply"
                  onclick={() => set(profilePatch(p))}
                  aria-label="Apply profile {p.name}"
                >
                  <Icon name="sliders" size={16} />
                  <span>{p.name}</span>
                </button>
                <IconButton
                  icon="trash"
                  label="Delete profile {p.name}"
                  size="sm"
                  onclick={() => removeProfile(p.name)}
                />
              </li>
            {/each}
          </ul>
        {:else}
          <p class="empty">No profiles yet.</p>
        {/if}
        {#if prefs.profiles.length < MAX_PROFILES}
          <form
            class="add"
            onsubmit={(e) => {
              e.preventDefault();
              saveProfile();
            }}
          >
            <TextField
              label="Save the current look as"
              placeholder="Night reading"
              maxlength={40}
              bind:value={profileName}
            />
            <Button
              variant="mode"
              size="sm"
              type="submit"
              disabled={!profileName.trim() || nameTaken}
              aria-label="Save profile"
            >
              Save
            </Button>
          </form>
          {#if nameTaken}<p class="warn" role="status">
              <Icon name="alert" size={14} /><span>That name is taken.</span>
            </p>{/if}
        {:else}
          <p class="hint">You have {MAX_PROFILES} profiles. Delete one to save another.</p>
        {/if}
      </section>
    {/if}
  </div>
</aside>

<style>
  .panel:focus-visible {
    outline: none;
  }
  .panel {
    position: absolute;
    z-index: 5;
    top: 56px;
    right: 12px;
    bottom: 12px;
    width: 384px;
    max-width: calc(100% - 24px);
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 14px 16px 0;
    border-radius: var(--radius-xl);
    background: var(--color-card);
    color: var(--color-text);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--shadow-3);
    overflow: hidden;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
  }
  /* The live preview page: a chapter opening and the first lines, drawn with the settings below. */
  .preview {
    position: relative;
    flex: none;
    height: 168px;
    margin: 0;
    padding: 16px 22px 0;
    border-radius: var(--radius-md);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    overflow: hidden;
    mask-image: linear-gradient(to bottom, #000 78%, transparent);
    -webkit-mask-image: linear-gradient(to bottom, #000 78%, transparent);
  }
  .preview p,
  .preview h3 {
    margin: 0;
  }
  .pk {
    text-align: center;
    font: 600 9px/1 var(--font-sans);
    letter-spacing: 0.22em;
    text-transform: uppercase;
    opacity: 0.55;
  }
  .preview h3 {
    margin: 5px 0 12px;
    text-align: center;
    font:
      500 22px/1.2 Newsreader,
      Georgia,
      serif;
  }
  .body-p {
    font-size: 0.82em;
    text-indent: inherit;
  }
  .body-p.dc {
    text-indent: 0;
  }
  .body-p.dc::first-line {
    font-variant-caps: small-caps;
    letter-spacing: 0.04em;
  }
  .body-p.dc::first-letter {
    float: left;
    padding: 0.05em 0.1em 0 0;
    font:
      600 3.1em/0.82 Newsreader,
      Georgia,
      serif;
  }
  .orn {
    margin: 6px 0 !important;
    text-align: center;
    opacity: 0.55;
  }
  .tabs {
    display: flex;
    flex-wrap: wrap;
    column-gap: 14px;
    flex: none;
    border-bottom: 1px solid var(--color-separator);
  }
  .tabs button {
    height: 34px;
    padding: 0 2px;
    border: none;
    border-bottom: 2px solid transparent;
    margin-bottom: -1px;
    background: none;
    color: var(--color-text-2);
    font-size: 13px;
    font-weight: 700;
    white-space: nowrap;
  }
  .tabs button:hover {
    color: var(--color-text);
  }
  .tabs button[aria-selected='true'] {
    color: var(--color-text);
    border-bottom-color: var(--mode-accent, var(--color-primary));
  }
  .body {
    flex: 1;
    min-height: 0;
    overflow: auto;
    margin: 0 -16px;
    padding: 2px 16px 16px;
  }
  section {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .line {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    font-size: 14px;
  }
  .line.stack {
    flex-direction: column;
    align-items: stretch;
    gap: 6px;
  }
  .line.stack :global(output) {
    min-width: 64px;
  }
  .grow {
    flex: 1;
    min-width: 0;
  }
  small {
    display: block;
    margin-top: 2px;
    font-size: 12px;
    color: var(--color-text-3);
    overflow-wrap: anywhere;
  }
  .acts {
    display: flex;
    align-items: center;
    gap: 4px;
  }
  .themes {
    display: grid;
    grid-template-columns: repeat(5, 1fr);
    gap: 6px;
  }
  .theme {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 2px;
    padding: 10px 0 8px;
    border-radius: var(--radius-md);
    border: 2px solid transparent;
    background: var(--bg);
    color: var(--ink);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
  }
  .theme:disabled {
    opacity: 0.5;
  }
  .theme.on {
    border-color: var(--color-primary);
  }
  .aa {
    font:
      italic 500 20px/1 Newsreader,
      Georgia,
      serif;
  }
  .nm {
    font-size: 11px;
    font-weight: 600;
  }
  select {
    max-width: 200px;
    padding: 6px 8px;
    border-radius: var(--radius-sm);
    border: 1px solid var(--color-hairline);
    background: var(--color-fill);
    color: var(--color-text);
    font: inherit;
    font-size: 13px;
  }
  .size {
    display: flex;
    align-items: center;
    gap: 10px;
  }
  output.val {
    min-width: 44px;
    text-align: center;
    font-weight: 600;
    font-size: 14px;
  }
  output.val.wide {
    min-width: 52px;
  }
  .swatch {
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .hex {
    font-size: 12px;
    color: var(--color-text-2);
  }
  input[type='color'] {
    width: 44px;
    height: 32px;
    padding: 2px;
    border: 1px solid var(--color-hairline);
    border-radius: var(--radius-sm);
    background: var(--color-fill);
  }
  .warn {
    display: flex;
    gap: 8px;
    align-items: flex-start;
    margin: 0;
    padding: 8px 10px;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 12px;
    line-height: 1.4;
  }
  .warn :global(svg) {
    flex: none;
    margin-top: 1px;
    color: var(--color-warning, var(--color-text-2));
  }
  .hint,
  .empty {
    margin: 0;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .reset {
    display: flex;
    justify-content: flex-end;
    margin-top: 4px;
  }
  .profiles {
    display: flex;
    flex-direction: column;
    gap: 6px;
    margin: 0;
    padding: 0;
    list-style: none;
  }
  .profiles li {
    display: flex;
    align-items: center;
    gap: 6px;
  }
  .apply {
    flex: 1;
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 40px;
    padding: 0 12px;
    border: none;
    border-radius: var(--radius-md);
    background: var(--color-fill);
    color: var(--color-text);
    font: inherit;
    font-size: 14px;
    font-weight: 600;
    text-align: start;
  }
  .apply:hover {
    background: var(--color-fill-hover, var(--color-fill));
  }
  .add {
    display: flex;
    align-items: flex-end;
    gap: 8px;
  }
  .add :global(.field) {
    flex: 1;
  }

  .chips {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 6px;
  }
  .chip {
    padding: 7px 6px;
    border-radius: var(--radius-sm);
    border: 1px solid var(--color-hairline);
    background: var(--color-fill);
    color: var(--color-text);
    font: inherit;
    font-size: 13px;
    cursor: pointer;
  }
  .chip.on {
    background: color-mix(in srgb, var(--mode-accent) 22%, transparent);
    border-color: var(--mode-accent);
  }
  .chip:focus-visible,
  .cell:focus-visible {
    outline: 2px solid var(--mode-accent);
    outline-offset: 1px;
  }
  .turnprev {
    position: relative;
    height: 84px;
    border-radius: var(--radius-sm);
    overflow: hidden;
    background: var(--color-fill);
    perspective: 400px;
    --dur: 1.6s;
  }
  .turnprev[data-speed='fast'] {
    --dur: 1s;
  }
  .turnprev[data-speed='slow'] {
    --dur: 2.8s;
  }
  .pg {
    position: absolute;
    inset: 8px 60px;
    border-radius: 3px;
    background: var(--color-card);
    box-shadow: 0 0 0 1px var(--color-hairline);
    background-image: repeating-linear-gradient(to bottom, transparent 0 9px, var(--color-hairline) 9px 10px);
  }
  .pg.over {
    animation: var(--dur) infinite ease-in-out turn-slide;
  }
  .turnprev[data-kind='none'] .pg.over {
    animation: none;
  }
  .turnprev[data-kind='fade'] .pg.over {
    animation-name: turn-fade;
  }
  .turnprev[data-kind='cover'] .pg.over {
    animation-name: turn-cover;
    box-shadow: 0 0 10px rgba(0, 0, 0, 0.3);
  }
  .turnprev[data-kind='curl'] .pg.over {
    animation-name: turn-curl;
    transform-origin: left center;
  }
  .turnprev[data-kind='scroll'] .pg.over {
    animation-name: turn-scroll;
  }
  .turnprev[data-still] .pg.over {
    animation: none;
  }
  @keyframes turn-slide {
    0%,
    15% {
      transform: translateX(14px);
      opacity: 0.3;
    }
    45%,
    100% {
      transform: none;
      opacity: 1;
    }
  }
  @keyframes turn-fade {
    0%,
    15% {
      opacity: 0;
    }
    45%,
    100% {
      opacity: 1;
    }
  }
  @keyframes turn-cover {
    0%,
    15% {
      transform: translateX(110%);
    }
    55%,
    100% {
      transform: none;
    }
  }
  @keyframes turn-curl {
    0%,
    10% {
      transform: none;
    }
    55%,
    100% {
      transform: rotateY(-100deg);
    }
  }
  @keyframes turn-scroll {
    0%,
    15% {
      transform: translateY(100%);
    }
    55%,
    100% {
      transform: none;
    }
  }
  .zones {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 4px;
    height: 150px;
  }
  .cell {
    border-radius: var(--radius-sm);
    border: 1px solid var(--color-hairline);
    background: var(--color-fill);
    color: var(--color-text-2);
    font: inherit;
    font-size: 12px;
    cursor: pointer;
  }
  .cell[data-a='next'] {
    background: color-mix(in srgb, var(--mode-accent) 28%, transparent);
    color: var(--color-text);
  }
  .cell[data-a='prev'] {
    background: color-mix(in srgb, var(--mode-accent) 12%, transparent);
    color: var(--color-text);
  }
  .cell[data-a='bookmark'] {
    background: color-mix(in srgb, var(--color-warning, #d9a441) 25%, transparent);
    color: var(--color-text);
  }
  .cell[data-a='none'] {
    opacity: 0.6;
  }
  .miniPage {
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    height: 110px;
    padding: 8px 12px;
    border-radius: var(--radius-sm);
    box-shadow: 0 0 0 1px var(--color-hairline);
    font-size: 10px;
  }
  .miniPage .bar {
    display: grid;
    grid-template-columns: 1fr auto 1fr;
    gap: 8px;
    opacity: 0.7;
    min-height: 12px;
    font-size: 10px;
    line-height: 12px;
  }
  .miniPage .bar.off {
    visibility: hidden;
  }
  .miniPage .bar span:first-child {
    text-align: left;
  }
  .miniPage .bar span:last-child {
    text-align: right;
  }
  .lines {
    display: flex;
    flex-direction: column;
    gap: 7px;
    margin: 0;
  }
  .lines i {
    display: block;
    height: 3px;
    border-radius: 2px;
    background: currentColor;
    opacity: 0.18;
  }
  fieldset.slots {
    margin: 0;
    padding: 0;
    border: 0;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .slots legend {
    padding: 0;
    margin-bottom: 6px;
    font-size: 12px;
    font-weight: 600;
    color: var(--color-text-3);
    text-transform: uppercase;
    letter-spacing: 0.06em;
  }
</style>
