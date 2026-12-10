<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';
  import Poster from '$lib/ds/components/Poster.svelte';
  import { contextMenu, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import type { ContinueCard } from '$lib/ipc/bindings';
  import { accent, cardLabel, detail, eyebrow, fraction } from './format';
  import MissingSourceSheet from './MissingSourceSheet.svelte';
  import { continueOn } from './store.svelte';

  /**
   * "Continue on": what your other signed-in devices play or read right now (or last), at the top of Home. One card
   * per device, at most three. Enter or a click resumes here at the same position; the × (or Delete) hides it until
   * that device publishes something newer; right-click: Open, Hide, Open title page. Nothing shows without cards.
   */
  const cards = $derived(continueOn.cards);

  // A playing video's clock runs on locally between reads.
  let elapsed = $state(0);
  $effect(() => {
    const readAt = continueOn.readAt;
    elapsed = Date.now() - readAt;
    if (!cards.some((c) => c.playing && c.kind === 'media')) return;
    const id = setInterval(() => (elapsed = Date.now() - readAt), 1000);
    return () => clearInterval(id);
  });

  const key = (e: KeyboardEvent, c: ContinueCard) => {
    if (e.key === 'Delete' || e.key === 'Backspace') {
      e.preventDefault();
      void continueOn.dismiss(c);
    }
  };

  const menu = (c: ContinueCard): MenuItem[] => [
    { label: 'Open', icon: 'play', run: () => void continueOn.open(c) },
    { label: 'Hide', icon: 'close', shortcut: 'Delete', run: () => void continueOn.dismiss(c) },
    { separator: true },
    { label: 'Open title page', icon: 'info', run: () => void continueOn.open(c, false) },
  ];
</script>

{#if cards.length}
  <section class="block" aria-labelledby="continue-on-title">
    <header>
      <h2 id="continue-on-title" class="t-title3">Continue on</h2>
      <span class="sub">From your other devices</span>
    </header>
    <div class="grid">
      {#each cards as c (c.deviceId)}
        <div class="card" class:playing={c.playing} use:contextMenu={() => menu(c)}>
          <button
            type="button"
            class="open"
            data-grid-item
            aria-label={cardLabel(c, elapsed)}
            onclick={() => void continueOn.open(c)}
            onkeydown={(e) => key(e, c)}
          >
            <span class="cover">
              <Poster
                src={c.cover}
                title={c.title}
                kind={c.kind === 'media' ? 'anime' : 'manga'}
                ratio={null}
              />
            </span>
            <span class="text">
              <span class="eyebrow" class:on={c.playing}>
                {#if c.playing}<span class="dot" aria-hidden="true"></span>{/if}
                <span>{eyebrow(c, elapsed)}</span>
              </span>
              <span class="title">{c.title}</span>
              <span class="detail">{detail(c, elapsed)}</span>
              <span class="bar" aria-hidden="true">
                <span style:width="{Math.round(fraction(c, elapsed) * 100)}%" style:background={accent(c)}
                ></span>
              </span>
            </span>
          </button>
          <button
            type="button"
            class="hide"
            aria-label="Hide"
            use:tooltip={'Hide'}
            onclick={() => void continueOn.dismiss(c)}
          >
            <Icon name="close" size={14} stroke={2.4} />
          </button>
        </div>
      {/each}
    </div>
  </section>
  <MissingSourceSheet />
{/if}

<style>
  .block {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  header {
    display: flex;
    align-items: baseline;
    gap: 14px;
    flex-wrap: wrap;
  }
  h2 {
    margin: 0;
  }
  .sub {
    font-size: 14px;
    color: var(--color-text-2);
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(340px, 1fr));
    gap: 18px;
  }
  .card {
    position: relative;
    background: var(--color-card);
    border-radius: var(--radius-md);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    transition: background var(--dur-fast);
  }
  .card.playing {
    box-shadow: inset 0 0 0 2px var(--color-accent-text);
  }
  .card:hover {
    background: var(--color-hover);
  }
  .open {
    display: flex;
    align-items: center;
    gap: 16px;
    width: 100%;
    padding: 16px;
    border-radius: var(--radius-md);
    text-align: left;
    color: var(--color-text);
  }
  .open:focus-visible {
    outline: 2px solid var(--color-accent-text);
    outline-offset: 2px;
  }
  .cover {
    flex: none;
    width: 72px;
    height: 104px;
    border-radius: 10px;
    overflow: hidden;
  }
  .text {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 5px;
    padding-right: 28px;
  }
  .eyebrow {
    display: flex;
    align-items: center;
    gap: 7px;
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .eyebrow.on {
    color: var(--color-accent-text);
  }
  .dot {
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--color-accent-text);
    animation: pulse 1.6s ease-in-out infinite;
  }
  .title {
    font-size: 18px;
    font-weight: 600;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .detail {
    font-size: 14px;
    color: var(--color-text-2);
  }
  .bar {
    display: block;
    height: 4px;
    border-radius: 2px;
    margin-top: 6px;
    background: var(--color-fill-2);
    overflow: hidden;
  }
  .bar > span {
    display: block;
    height: 100%;
    border-radius: 2px;
  }
  .hide {
    position: absolute;
    top: 6px;
    right: 6px;
    width: 32px;
    height: 32px;
    display: grid;
    place-items: center;
    border-radius: 8px;
    color: var(--color-text-2);
  }
  .hide:hover {
    background: var(--color-fill);
    color: var(--color-text);
  }
  .hide:focus-visible {
    outline: 2px solid var(--color-accent-text);
  }
  @keyframes pulse {
    0%,
    100% {
      opacity: 1;
    }
    50% {
      opacity: 0.35;
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .dot {
      animation: none;
    }
  }
  :global(:root[data-reduce-motion='on']) .dot {
    animation: none;
  }
</style>
