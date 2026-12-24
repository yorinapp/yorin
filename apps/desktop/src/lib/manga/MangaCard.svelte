<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';
  import { contextMenu, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { openMenu } from './menu';
  import type { PosterKind } from '$lib/ds/components/poster';
  import Cover from './Cover.svelte';

  /**
   * A manga or video poster in a grid (library, browse, relations). Comfortable puts the title under the cover;
   * compact sets it on the cover. Hover lifts it with the section's glow and, where the caller gives the actions,
   * shows Play and "…" (the same menu as right-click). Selection shows a ring and a check; info sits in quiet badges,
   * the progress as a thin bar along the bottom of the cover.
   */
  let {
    id,
    title,
    thumbnailUrl,
    kind,
    href,
    subtitle,
    unread = 0,
    source,
    serverBadge,
    downloaded = false,
    language,
    marks = [],
    inLibrary = false,
    pinned = false,
    compact = false,
    selected = false,
    selecting = false,
    progress,
    playLabel = 'Continue',
    onplay,
    menu,
    onselect,
    onvisible,
    oncoverfail,
  }: {
    id: number | string;
    title: string;
    thumbnailUrl: string | null;
    /** The placeholder's kind (novels get a generated title cover); manga by default. */
    kind?: PosterKind;
    href: string;
    subtitle?: string;
    unread?: number;
    source?: string;
    /** A title from one of your servers: the server type's icon in the top right corner, its name as the label. */
    serverBadge?: { icon: string; label: string };
    /** A downloaded tick (bottom left): something of it is downloaded. */
    downloaded?: boolean;
    /** A short language tag beside it (EN, SUB, DUB). */
    language?: string;
    /** Small status marks beside it (library insights: stalled, tracker status). */
    marks?: { icon: string; label: string; tone?: string }[];
    inLibrary?: boolean;
    /** Pinned to the top of the library: a pin badge, first in the badge row. */
    pinned?: boolean;
    compact?: boolean;
    selected?: boolean;
    /** In selection mode a plain click toggles instead of opening. */
    selecting?: boolean;
    /** Read or watched so far, 0…1: a bar along the cover's bottom edge (left out at 0). */
    progress?: number;
    /** The hover Play button's label (screen readers and tooltip). */
    playLabel?: string;
    /** Hover Play: continue reading or watching. */
    onplay?: () => void;
    menu?: () => MenuItem[];
    /** Called for modifier clicks (and every click while selecting); return true when handled. */
    onselect?: (e: MouseEvent) => boolean;
    /** Called once, when the card first scrolls into view (lazy lookups); costs nothing when not given. */
    onvisible?: () => void;
    /** The cover image failed to load. */
    oncoverfail?: () => void;
  } = $props();

  function visible(node: HTMLElement) {
    if (!onvisible || typeof IntersectionObserver === 'undefined') return;
    const io = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) {
          onvisible();
          io.disconnect();
        }
      },
      { rootMargin: '200px' },
    );
    io.observe(node);
    return { destroy: () => io.disconnect() };
  }

  function click(e: MouseEvent) {
    if (!onselect) return;
    if (selecting || e.metaKey || e.ctrlKey || e.shiftKey) {
      if (onselect(e)) e.preventDefault();
    }
  }
  const hover = $derived(!selecting && (!!onplay || !!menu));
  let coverH = $state(0);
</script>

<div class="wrap" class:compact class:selected use:visible>
  <a
    class="card"
    {href}
    data-grid-item
    data-entry-id={id}
    aria-current={selected ? 'true' : undefined}
    onclick={click}
    use:contextMenu={menu ?? []}
  >
    <div class="cover" bind:clientHeight={coverH}>
      <Cover src={thumbnailUrl} seed={String(id)} {title} {kind} onfail={oncoverfail} />
      {#if hover}<span class="shade" aria-hidden="true"></span>{/if}
      <div class="badges">
        {#if pinned}<span class="b pin" role="img" title="Pinned" aria-label="Pinned">
            <Icon name="pin" size={11} stroke={2.6} />
          </span>{/if}
        {#if unread > 0}<span class="b unread tabular" aria-label="{unread} new">{unread}</span>{/if}
        {#if inLibrary}<span class="b lib" title="In your library">
            <Icon name="check" size={11} stroke={3} />
          </span>{/if}
      </div>
      {#if source}<span class="b src">{source}</span>{:else if serverBadge}<span
          class="b srv"
          role="img"
          title={serverBadge.label}
          aria-label={serverBadge.label}
        >
          <Icon name={serverBadge.icon} size={12} stroke={2.2} />
        </span>{/if}
      {#if downloaded || language || marks.length}
        <div class="foot" class:raised={compact}>
          {#if downloaded}<span class="b dl" role="img" title="Downloaded" aria-label="Downloaded">
              <Icon name="check" size={11} stroke={3} />
            </span>{/if}
          {#if language}<span class="b lang">{language}</span>{/if}
          {#each marks as m (m.label)}
            <span class="b mk {m.tone ?? ''}" role="img" title={m.label} aria-label={m.label}>
              <Icon name={m.icon} size={11} stroke={2.6} />
            </span>
          {/each}
        </div>
      {/if}
      {#if compact}
        <span class="overlay"><span class="name clamp-2">{title}</span></span>
      {/if}
      {#if progress && progress > 0}
        <span class="bar" aria-hidden="true"><span style:width="{Math.min(1, progress) * 100}%"></span></span>
      {/if}
      {#if selecting}
        <span class="tick" class:on={selected}><Icon name="check" size={13} stroke={3} /></span>
      {/if}
    </div>
    {#if !compact}
      <span class="name clamp-2">{title}</span>
      {#if subtitle}<span class="sub">{subtitle}</span>{/if}
    {/if}
  </a>
  {#if hover}
    <!-- Mouse shortcuts over the cover; the keyboard has Enter and the context menu for the same actions. -->
    <div class="actions" style:height={coverH ? `${coverH}px` : undefined}>
      {#if onplay}
        <button
          type="button"
          class="play"
          tabindex="-1"
          aria-label="{playLabel} {title}"
          title={playLabel}
          onclick={onplay}
        >
          <Icon name="play" size={16} fill />
        </button>
      {/if}
      {#if menu}
        <button
          type="button"
          class="more"
          tabindex="-1"
          aria-label="More for {title}"
          title="More"
          onclick={(e) => openMenu(e, menu())}
        >
          <Icon name="more" size={16} stroke={2.2} />
        </button>
      {/if}
    </div>
  {/if}
</div>

<style>
  .wrap {
    position: relative;
    min-width: 0;
  }
  .card {
    display: flex;
    flex-direction: column;
    gap: 3px;
    min-width: 0;
    border-radius: var(--radius-md);
    outline-offset: 4px;
  }
  .cover {
    position: relative;
    border-radius: var(--radius-md);
    overflow: hidden;
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--shadow-1);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out);
    margin-bottom: 6px;
  }
  .wrap:hover .cover,
  .card:focus-visible .cover {
    transform: var(--lift);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--glow);
  }
  .card:active .cover {
    transform: scale(0.98);
  }
  .selected .cover,
  .selected:hover .cover {
    transform: scale(0.96);
    box-shadow:
      0 0 0 2.5px var(--mode-accent, var(--color-primary)),
      var(--shadow-1);
  }
  /* Hover: a dark wash from the bottom and the two buttons (opacity only). */
  .shade {
    position: absolute;
    inset: 0;
    background: linear-gradient(0deg, rgb(11 10 28 / 0.82), rgb(11 10 28 / 0) 55%);
    opacity: 0;
    transition: opacity var(--dur-slow) var(--ease-out);
    pointer-events: none;
  }
  .wrap:hover .shade {
    opacity: 1;
  }
  .actions {
    position: absolute;
    left: 0;
    right: 0;
    top: 0;
    /* The cover's measured height (set inline), so the buttons sit at its bottom whatever its ratio. */
    aspect-ratio: 2 / 3;
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
    padding: 12px;
    pointer-events: none;
    opacity: 0;
    transform: var(--lift);
    transition: opacity var(--dur-slow) var(--ease-out);
  }
  .wrap:hover .actions {
    opacity: 1;
  }
  .compact .actions {
    align-items: flex-start;
  }
  .actions button {
    pointer-events: auto;
    display: grid;
    place-items: center;
    border: none;
    border-radius: 999px;
    transition: transform var(--dur-lift) var(--ease-lift);
  }
  .actions button:hover {
    transform: scale(1.08);
  }
  .play {
    width: 40px;
    height: 40px;
    background: #fff;
    color: #0b0a1c;
    box-shadow: 0 8px 20px -6px rgb(0 0 0 / 0.5);
  }
  .more {
    width: 32px;
    height: 32px;
    margin-left: auto;
    background: rgb(255 255 255 / 0.18);
    color: #fff;
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
  }
  .badges {
    position: absolute;
    top: 8px;
    left: 8px;
    display: flex;
    gap: 4px;
  }
  .b {
    height: 20px;
    min-width: 20px;
    padding: 0 7px;
    border-radius: 999px;
    display: inline-grid;
    place-items: center;
    font-size: 11px;
    font-weight: 800;
    line-height: 1;
  }
  .foot {
    position: absolute;
    left: 8px;
    bottom: 10px;
    z-index: 1;
    display: flex;
    gap: 4px;
  }
  .foot.raised {
    bottom: auto;
    top: 32px;
  }
  .dl {
    width: 22px;
    height: 22px;
    padding: 0;
    background: rgb(11 10 28 / 0.7);
    color: var(--sys-green);
  }
  .mk {
    width: 22px;
    height: 22px;
    padding: 0;
    background: rgb(11 10 28 / 0.7);
    color: #fff;
  }
  .mk.success {
    color: var(--sys-green);
  }
  .mk.warning {
    color: var(--sys-orange);
  }
  .mk.danger {
    color: var(--sys-red);
  }
  .mk.info {
    color: var(--sys-blue);
  }
  .lang {
    background: rgb(11 10 28 / 0.6);
    color: #fff;
    font-size: 10px;
    letter-spacing: 0.04em;
    text-transform: uppercase;
  }
  .unread {
    background: var(--mode-accent, var(--color-primary));
    color: var(--mode-on, #fff);
    box-shadow: 0 4px 14px -4px var(--mode-accent, var(--color-primary));
  }
  .pin {
    width: 20px;
    padding: 0;
    background: rgb(11 10 28 / 0.7);
    color: #fff;
  }
  .lib {
    padding: 0;
    background: rgb(11 10 28 / 0.6);
    color: #fff;
  }
  .src {
    position: absolute;
    top: 8px;
    right: 8px;
    max-width: calc(100% - 50px);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    display: block;
    line-height: 20px;
    background: rgb(11 10 28 / 0.6);
    color: #fff;
    font-weight: 600;
  }
  .srv {
    position: absolute;
    top: 8px;
    right: 8px;
    width: 24px;
    height: 24px;
    padding: 0;
    background: rgb(11 10 28 / 0.6);
    color: #fff;
    box-shadow: 0 0 0 0.5px rgb(255 255 255 / 0.18);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
  }
  .bar {
    position: absolute;
    left: 0;
    right: 0;
    bottom: 0;
    height: 4px;
    background: rgb(255 255 255 / 0.18);
  }
  .bar span {
    display: block;
    height: 100%;
    background: var(--mode-accent, var(--color-primary));
  }
  .overlay {
    position: absolute;
    inset: auto 0 0 0;
    padding: 28px 9px 10px;
    background: linear-gradient(180deg, transparent, rgb(0 0 0 / 0.78));
    color: #fff;
  }
  .overlay .name {
    font-size: 12.5px;
    text-shadow: 0 1px 6px rgb(0 0 0 / 0.4);
  }
  .tick {
    position: absolute;
    right: 8px;
    bottom: 8px;
    width: 22px;
    height: 22px;
    border-radius: 50%;
    display: grid;
    place-items: center;
    color: transparent;
    background: rgb(0 0 0 / 0.35);
    box-shadow: inset 0 0 0 1.5px rgb(255 255 255 / 0.85);
  }
  .tick.on {
    background: var(--mode-accent, var(--color-primary));
    color: var(--mode-on, #fff);
    box-shadow: none;
  }
  .name {
    font-size: 13.5px;
    font-weight: 700;
    line-height: 1.3;
  }
  .sub {
    font-size: 12px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
</style>
