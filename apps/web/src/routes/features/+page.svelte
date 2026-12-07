<script lang="ts">
  import { afterNavigate, replaceState } from '$app/navigation';
  import { page } from '$app/state';
  import Seo from '$lib/components/Seo.svelte';
  import Icon, { type IconName } from '$lib/components/Icon.svelte';
  import {
    areas,
    platforms,
    statusLabels,
    statusOn,
    countOn,
    type Feature,
    type PlatformId,
    type Status,
  } from '$lib/features.ts';

  let selected = $state<PlatformId | 'all'>('all');

  // Client only: the prerendered page has no query string, so it always starts with every app.
  afterNavigate(() => {
    const p = new URLSearchParams(location.search).get('platform');
    selected = p && platforms.some((x) => x.id === p) ? (p as PlatformId) : 'all';
  });

  function choose(id: PlatformId | 'all') {
    selected = id;
    const u = new URL(location.href);
    if (id === 'all') u.searchParams.delete('platform');
    else u.searchParams.set('platform', id);
    replaceState(u, page.state);
  }

  const statusIcon: Record<Status, IconName> = { available: 'check', soon: 'clock', no: 'minus' };

  const platform = $derived(platforms.find((p) => p.id === selected));
  /** With one app picked, features it lacks are listed as text, so the legend drops their marker. */
  const legend = $derived<Status[]>(platform ? ['available', 'soon'] : ['available', 'soon', 'no']);
  const counts = $derived(platform ? countOn(platform.id) : null);

  const view = $derived.by(() => {
    const id = platform?.id;
    return areas
      .map((a) => {
        if (!id) return { area: a, shown: a.features, hidden: [] as Feature[] };
        const rank = (f: Feature) => (statusOn(f, id) === 'available' ? 0 : 1);
        const shown = a.features.filter((f) => statusOn(f, id) !== 'no').sort((x, y) => rank(x) - rank(y));
        const hidden = a.features.filter((f) => statusOn(f, id) === 'no');
        return { area: a, shown, hidden };
      })
      .filter((v) => v.shown.length > 0);
  });
</script>

<Seo
  title="Features"
  path="/features"
  description="Which Yorin app has what: manga, anime, movies and TV features on iPhone, Android, Android TV, Mac, Windows and Linux."
/>

<div class="container page">
  <header class="head">
    <p class="eyebrow">Features</p>
    <h1>What each app can do</h1>
    <p class="lede">
      Yorin is one app on iPhone, Android, Android TV, Mac, Windows and Linux. Most features are everywhere;
      this page shows where each one is.
    </p>
  </header>

  <div class="filter" role="group" aria-label="Show features for">
    <button type="button" class="pill" aria-pressed={selected === 'all'} onclick={() => choose('all')}>
      All apps
    </button>
    {#each platforms as p (p.id)}
      <button type="button" class="pill" aria-pressed={selected === p.id} onclick={() => choose(p.id)}>
        {p.label}
      </button>
    {/each}
  </div>

  <p class="summary" aria-live="polite">
    {#if platform && counts}
      {counts.available} features on {platform.label}{counts.soon ? `, ${counts.soon} more coming soon` : ''}.
    {:else}
      Pick an app to see only what it has.
    {/if}
  </p>

  <nav class="jump" aria-label="Feature areas">
    {#each view as v (v.area.id)}
      <a class="chip" href="#{v.area.id}"><Icon name={v.area.icon} size={16} />{v.area.title}</a>
    {/each}
  </nav>

  <ul class="legend" aria-label="Legend">
    {#each legend as s (s)}
      <li class="lg {s}"><Icon name={statusIcon[s]} size={14} stroke={2.25} />{statusLabels[s]}</li>
    {/each}
  </ul>

  {#each view as { area, shown, hidden } (area.id)}
    <section class="area" id={area.id} aria-labelledby="h-{area.id}">
      <h2 id="h-{area.id}"><span class="aicon"><Icon name={area.icon} size={20} /></span>{area.title}</h2>
      <p class="atext">{area.text}</p>
      <ul class="grid">
        {#each shown as f (f.id)}
          <li class="card item">
            <h3>{f.name}</h3>
            <p>{f.text}</p>
            {#if f.note}<p class="note">{f.note}</p>{/if}
            {#if !platform}
              <ul class="badges">
                {#each platforms as p (p.id)}
                  {@const s = statusOn(f, p.id)}
                  <li
                    class="badge {s}"
                    title="{p.label}: {statusLabels[s]}"
                    aria-label="{p.label}: {statusLabels[s]}"
                  >
                    <span aria-hidden="true">{p.short}</span>
                    <Icon name={statusIcon[s]} size={13} stroke={2.25} />
                  </li>
                {/each}
              </ul>
            {:else if statusOn(f, platform.id) === 'soon'}
              <p class="status soon"><Icon name="clock" size={14} stroke={2.25} />Coming soon</p>
            {/if}
          </li>
        {/each}
      </ul>
      {#if hidden.length}
        <p class="missing">Not on {platform?.label}: {hidden.map((f) => f.name).join(', ')}.</p>
      {/if}
    </section>
  {/each}
</div>

<style>
  .page {
    padding-top: clamp(32px, 6vw, 64px);
    padding-bottom: var(--space-11);
  }
  .head {
    max-width: 720px;
    margin-bottom: var(--space-7);
  }
  .head h1 {
    margin: var(--space-3) 0 var(--space-4);
    font-size: clamp(36px, 5vw, 52px);
    letter-spacing: -0.03em;
    line-height: 1.05;
  }
  .filter,
  .jump {
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-2);
  }
  .pill {
    height: 36px;
    padding: 0 var(--space-4);
    border-radius: var(--radius-pill);
    border: 1px solid var(--color-hairline);
    background: var(--color-fill);
    color: var(--color-text);
    font: inherit;
    font-size: 14px;
    font-weight: 500;
    cursor: pointer;
    transition:
      background var(--dur-base) var(--ease-out),
      color var(--dur-base) var(--ease-out);
  }
  .pill:hover {
    background: var(--color-fill-2);
  }
  .pill[aria-pressed='true'] {
    background: var(--color-primary);
    color: var(--color-on-primary);
    border-color: transparent;
  }
  .pill:focus-visible,
  .chip:focus-visible {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .summary {
    margin-top: var(--space-4);
    color: var(--color-text-2);
    font-size: 15px;
  }
  .jump {
    margin-top: var(--space-5);
    flex-wrap: nowrap;
    overflow-x: auto;
    padding-bottom: var(--space-2);
    scrollbar-width: thin;
  }
  .jump .chip {
    flex: none;
  }
  .chip:hover {
    background: var(--color-fill-2);
  }
  .legend {
    list-style: none;
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-2) var(--space-5);
    margin-top: var(--space-4);
    font-size: var(--text-footnote);
    color: var(--color-text-2);
  }
  .lg {
    display: inline-flex;
    align-items: center;
    gap: 6px;
  }
  .lg.soon {
    color: var(--color-accent-text);
  }
  .area {
    margin-top: var(--space-10);
    scroll-margin-top: calc(var(--header-h) + var(--space-4));
  }
  .area h2 {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    font-size: var(--text-title2);
  }
  .aicon {
    display: grid;
    place-items: center;
    width: 36px;
    height: 36px;
    border-radius: var(--radius-md);
    background: var(--color-primary-soft);
    color: var(--color-accent-text);
  }
  .atext {
    margin: var(--space-2) 0 var(--space-5);
    color: var(--color-text-2);
  }
  .grid {
    list-style: none;
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(min(100%, 260px), 1fr));
    gap: var(--space-4);
  }
  .item {
    padding: var(--space-5);
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    border-radius: var(--radius-lg);
  }
  .item h3 {
    font-size: var(--text-headline);
  }
  .item p {
    color: var(--color-text-2);
    font-size: 14px;
  }
  .item .note {
    color: var(--color-text-3);
    font-size: var(--text-footnote);
  }
  .badges {
    list-style: none;
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    margin-top: auto;
    padding-top: var(--space-3);
  }
  .badge {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    padding: 2px 8px;
    border-radius: var(--radius-pill);
    font-size: var(--text-caption);
    font-weight: 500;
    background: var(--color-fill);
    color: var(--color-text);
  }
  .badge.soon {
    background: var(--color-primary-soft);
    color: var(--color-accent-text);
  }
  .badge.no {
    background: transparent;
    color: var(--color-text-3);
    border: 1px dashed var(--color-separator);
  }
  .item .status {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    align-self: flex-start;
    margin-top: auto;
    padding: 2px 10px;
    border-radius: var(--radius-pill);
    font-size: var(--text-caption);
    font-weight: 600;
    background: var(--color-primary-soft);
    color: var(--color-accent-text);
  }
  .missing {
    margin-top: var(--space-4);
    color: var(--color-text-3);
    font-size: 14px;
  }
  @media (prefers-reduced-motion: reduce) {
    .pill {
      transition: none;
    }
  }
</style>
