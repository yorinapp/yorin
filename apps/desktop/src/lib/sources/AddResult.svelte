<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Chip from '$lib/ds/components/Chip.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconSquare from '$lib/ds/components/IconSquare.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import type { InstallState } from './available';
  import { langLabel } from './builders';
  import { langCode, pickDetail } from './languageGroups';

  /**
   * The Add dialog's result, the same for every format: what the link is (tile, name, facts, pills), and what it offers
   * as a pick list with search (⌘F) where Enter runs the main action. A source with no icon gets a letter tile.
   */
  export interface PickRow {
    id: string;
    name: string;
    iconUrl: string | null;
    lang?: string;
    langs?: string[];
    version?: string;
    popular?: boolean;
    nsfw?: boolean;
    installed?: boolean;
    /** Why it can't be installed. */
    reason?: string | null;
    /** Instead of the languages: what it is. */
    detail?: string;
  }

  let {
    name,
    line,
    icon = null,
    glyph,
    pills = [],
    description = null,
    notes = [],
    warn = null,
    rows = [],
    selectable = false,
    picked = $bindable({}),
    states = {},
    languages = [],
    hiddenLanguages = 0,
    onlanguages,
    more = 0,
    onmore,
    selected = null,
    primary,
    secondary,
  }: {
    name: string;
    line: string;
    icon?: string | null;
    glyph?: { icon: string; color: string };
    pills?: { text: string; tone?: 'ok' | 'warn' }[];
    description?: string | null;
    notes?: string[];
    warn?: string | null;
    rows?: PickRow[];
    selectable?: boolean;
    picked?: Record<string, true>;
    states?: Record<string, InstallState>;
    /** Your languages, for the filter chips. */
    languages?: string[];
    /** Languages the repo has that your setting hides. */
    hiddenLanguages?: number;
    onlanguages?: (e: MouseEvent) => void;
    /** Rows on the repo's own page beyond these. */
    more?: number;
    onmore?: () => void;
    /** "3 selected". */
    selected?: number | null;
    primary?: { label: string; run: () => void; loading?: boolean; disabled?: boolean };
    secondary?: { label: string; run: () => void };
  } = $props();

  const FIRST = 60;
  let query = $state('');
  let limit = $state(FIRST);
  let only = $state<string | null>(null);
  let field = $state<HTMLInputElement>();

  const langsOf = (r: PickRow) => (r.langs?.length ? r.langs : r.lang !== undefined ? [r.lang] : []);
  const has = (r: PickRow, code: string) => langsOf(r).some((l) => langCode(l) === langCode(code));
  const chips = $derived(
    languages
      .map((code) => ({ code, count: rows.filter((r) => has(r, code)).length }))
      .filter((c) => c.count),
  );
  const shown = $derived.by(() => {
    const q = query.trim().toLowerCase();
    return rows.filter((r) => (!q || r.name.toLowerCase().includes(q)) && (!only || has(r, only)));
  });
  const can = (r: PickRow) => !r.installed && !r.reason;
  const pickable = $derived(shown.filter(can));
  const allPicked = $derived(pickable.length > 0 && pickable.every((r) => picked[r.id]));

  function toggle(r: PickRow) {
    if (!selectable || !can(r) || primary?.loading) return;
    if (picked[r.id]) {
      const { [r.id]: _, ...rest } = picked;
      picked = rest;
    } else picked = { ...picked, [r.id]: true };
  }
  function selectAll() {
    const ids = new Set(pickable.map((r) => r.id));
    picked = allPicked
      ? (Object.fromEntries(Object.entries(picked).filter(([id]) => !ids.has(id))) as Record<string, true>)
      : { ...picked, ...Object.fromEntries(pickable.map((r) => [r.id, true as const])) };
  }

  function onkey(e: KeyboardEvent) {
    if (e.defaultPrevented || e.isComposing) return;
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'f') {
      if (!field) return;
      e.preventDefault();
      field.focus();
      return;
    }
    if (e.key !== 'Enter' || e.metaKey || e.ctrlKey || e.altKey) return;
    // A button, link or sign-in form handles its own Enter.
    const t = e.target as HTMLElement | null;
    if (t?.closest('button, a, form')) return;
    if (!primary || primary.disabled || primary.loading) return;
    e.preventDefault();
    primary.run();
  }
</script>

<svelte:window onkeydown={onkey} />

<div class="card">
  <div class="head">
    {#if glyph}
      <IconSquare icon={glyph.icon} color={glyph.color} size={44} />
    {:else}
      <SourceIcon src={icon} {name} size={44} />
    {/if}
    <span class="main">
      <span class="title">{name}</span>
      <span class="sub">{line}</span>
    </span>
    {#each pills as p (p.text)}
      <span class="pill {p.tone ?? ''}">
        {#if p.tone === 'ok'}<Icon name="check" size={12} stroke={3} />{/if}{p.text}
      </span>
    {/each}
  </div>
  {#if description}<p class="desc">{description}</p>{/if}
  {#each notes as n (n)}<p class="note">{n}</p>{/each}
  {#if warn}<p class="warn">{warn}</p>{/if}
</div>

{#if rows.length}
  <div class="tools">
    <div class="search">
      <SearchField bind:value={query} bind:el={field} placeholder="Search {rows.length} sources  ⌘F" />
    </div>
    {#each chips as c (c.code)}
      <Chip selected={only === c.code} onclick={() => (only = only === c.code ? null : c.code)}>
        {langLabel(c.code)}
        {c.count}
      </Chip>
    {/each}
    {#if hiddenLanguages && onlanguages}
      <Button size="sm" variant="secondary" onclick={onlanguages} aria-label="Source languages">
        + {hiddenLanguages}
      </Button>
    {/if}
  </div>
  {#if selectable}
    <div class="sech">
      <span class="eyebrow">PICK WHAT TO INSTALL</span>
      {#if pickable.length}
        <button type="button" class="link" onclick={selectAll}>
          {allPicked ? 'Select none' : `Select all ${pickable.length}`}
        </button>
      {/if}
    </div>
  {/if}
  <div class="list">
    {#each shown.slice(0, limit) as r (r.id)}
      {@const st = states[r.id]}
      <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions -->
      <div
        class="row"
        class:on={!!picked[r.id]}
        class:dim={r.installed || !!r.reason}
        onclick={() => toggle(r)}
      >
        {#if selectable}
          <button
            type="button"
            class="check"
            class:on={!!picked[r.id] || r.installed}
            role="checkbox"
            aria-checked={!!picked[r.id] || !!r.installed}
            aria-label={r.name}
            disabled={!can(r)}
            onclick={(e) => (e.stopPropagation(), toggle(r))}
          >
            {#if picked[r.id] || r.installed}<Icon name="check" size={12} stroke={3} />{/if}
          </button>
        {/if}
        <SourceIcon src={r.iconUrl} name={r.name} size={32} />
        <span class="main">
          <span class="name">
            {r.name}
            {#if r.nsfw}<span class="tag">18+</span>{/if}
            {#if r.popular}<span class="tag">POPULAR</span>{/if}
          </span>
          {#if r.reason}<span class="sub bad">{r.reason}</span>{/if}
        </span>
        <span class="col langs">{r.detail ?? pickDetail(langsOf(r), langLabel)}</span>
        <span class="col ver">
          {#if st === 'installing'}Installing…{:else if st === 'queued'}Waiting{:else if st === 'failed'}<span
              class="bad"
            >
              Failed
            </span>{:else if st === 'done' || r.installed}<span class="ok">
              Installed
            </span>{:else}{r.version ?? ''}{/if}
        </span>
      </div>
    {:else}
      <div class="row"><span class="sub">Nothing matches.</span></div>
    {/each}
    {#if onmore && more + Math.max(0, shown.length - limit) > 0}
      <button type="button" class="more" onclick={onmore}>
        <span>{more + Math.max(0, shown.length - limit)} more on the repo's page</span>
        <Icon name="forward" size={14} />
      </button>
    {:else if shown.length > limit}
      <button type="button" class="more" onclick={() => (limit += FIRST)}>
        <span>Show {shown.length - limit} more</span>
        <Icon name="chevron-down" size={14} />
      </button>
    {/if}
  </div>
{/if}

{#if primary || secondary}
  <div class="foot">
    <span class="count">{selected === null ? '' : `${selected} selected`}</span>
    {#if secondary}
      <Button variant="ghost" disabled={primary?.loading} onclick={secondary.run}>{secondary.label}</Button>
    {/if}
    {#if primary}
      <Button variant="mode" loading={primary.loading} disabled={primary.disabled} onclick={primary.run}>
        {primary.label}
      </Button>
    {/if}
  </div>
{/if}

<style>
  .card {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 14px;
    border-radius: 12px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .head {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  .main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .title {
    font-size: 16px;
    font-weight: 700;
  }
  .sub,
  .note {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .desc {
    font-size: 13px;
    color: var(--color-text-2);
    display: -webkit-box;
    -webkit-line-clamp: 3;
    line-clamp: 3;
    -webkit-box-orient: vertical;
    overflow: hidden;
  }
  .warn {
    font-size: 13px;
    color: var(--sys-orange);
  }
  .pill {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    padding: 5px 9px;
    border-radius: 10px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 12px;
    font-weight: 600;
    white-space: nowrap;
  }
  .pill.ok {
    background: color-mix(in srgb, var(--sys-green) 16%, transparent);
    color: var(--sys-green);
  }
  .pill.warn {
    background: color-mix(in srgb, var(--sys-orange) 18%, transparent);
    color: var(--sys-orange);
  }
  .tools {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px;
  }
  .search {
    flex: 1;
    min-width: 200px;
  }
  .sech {
    display: flex;
    justify-content: space-between;
    align-items: center;
  }
  .eyebrow {
    font-size: 12px;
    font-weight: 600;
    letter-spacing: 0.06em;
    color: var(--color-text-3);
  }
  .link {
    border: none;
    background: none;
    padding: 0;
    color: var(--mode-accent);
    font-size: 13px;
    font-weight: 600;
  }
  .list {
    flex: none;
    border-radius: 12px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    overflow: hidden;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 50px;
    padding: 9px 14px;
    border-bottom: 1px solid var(--color-hairline);
  }
  .row:hover {
    background: var(--color-hover);
  }
  .row.dim .main {
    opacity: 0.6;
  }
  .check {
    flex: none;
    display: grid;
    place-items: center;
    width: 22px;
    height: 22px;
    padding: 0;
    border-radius: 50%;
    border: 2px solid var(--color-text-3);
    background: none;
    color: var(--mode-on, #fff);
  }
  .check.on {
    border-color: var(--mode-accent);
    background: var(--mode-accent);
  }
  .name {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 14px;
    font-weight: 600;
  }
  .tag {
    padding: 2px 6px;
    border-radius: 6px;
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.04em;
    background: color-mix(in srgb, var(--mode-accent) 16%, transparent);
    color: var(--mode-accent);
  }
  .col {
    font-size: 12px;
    color: var(--color-text-2);
    flex: none;
  }
  .langs {
    width: 160px;
  }
  .ver {
    width: 70px;
    color: var(--color-text-3);
  }
  .ok {
    color: var(--sys-green);
  }
  .bad {
    color: var(--sys-red);
  }
  .more {
    display: flex;
    justify-content: space-between;
    align-items: center;
    width: 100%;
    padding: 12px 14px;
    border: none;
    background: none;
    color: var(--color-text-2);
    font: inherit;
    font-size: 14px;
  }
  .foot {
    position: sticky;
    bottom: calc(clamp(18px, 3vh, 28px) * -1);
    display: flex;
    align-items: center;
    gap: 10px;
    margin: 0 calc(clamp(18px, 3vh, 28px) * -1) calc(clamp(18px, 3vh, 28px) * -1);
    padding: 14px clamp(18px, 3vh, 28px);
    border-top: 1px solid var(--color-hairline);
    background: var(--color-bg);
  }
  .count {
    flex: 1;
    font-size: 13px;
    color: var(--color-text-2);
  }
</style>
