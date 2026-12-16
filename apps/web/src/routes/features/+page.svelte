<script lang="ts">
  import Seo from '$lib/components/Seo.svelte';
  import TypeIcon, { type TypeName } from '$lib/components/TypeIcon.svelte';
  import { device, groupOf, type DeviceGroup } from '$lib/device.svelte.ts';
  import { areas, platforms, statusLabels, statusOn, type PlatformId } from '$lib/features.ts';

  const areaIcon: Record<string, TypeName> = {
    reader: 'manga',
    sources: 'manhwa',
    media: 'movie',
    novels: 'novel',
    player: 'tv',
  };

  // The column to point out: the visitor's own device (picked on the first visit, changeable). 0 = none.
  const columnOf: Record<DeviceGroup, PlatformId> = {
    iphone: 'ios',
    android: 'android',
    androidtv: 'androidTv',
    mac: 'desktop',
    windows: 'desktop',
    linux: 'desktop',
  };
  let picked = $state<PlatformId | 'none' | null>(null);
  const mine = $derived.by(() => {
    const g = device.ready ? groupOf(device.key) : null;
    return g ? columnOf[g] : 'none';
  });
  const hl = $derived<PlatformId | 'none'>(picked ?? mine);

  // On a phone, the table is wide; the visitor's column comes first so it is on screen without scrolling.
  const cols = $derived(
    hl === 'none'
      ? platforms
      : [...platforms.filter((p) => p.id === hl), ...platforms.filter((p) => p.id !== hl)],
  );
</script>

<Seo
  title="Features"
  path="/features"
  description="Which Yorin app has what: manga, anime, movies and TV and books on iPhone, iPad, Android, Android TV and desktop (Mac, Windows and Linux)."
  image="/og-features.png"
  imageAlt="Yorin features card: what each Yorin app can do"
/>

<div class="container page">
  <div class="intro">
    <h1>Everything Yorin does.</h1>
    <p class="lede">
      The same app on every device, with a few things that only make sense on one of them. Desktop is one app
      for Mac, Windows and Linux; Android TV runs the Android app with a home screen built for the remote.
    </p>
    <div class="hl">
      <span id="hl-l" class="small mut">Highlight</span>
      <div role="group" aria-labelledby="hl-l" class="hl-btns">
        <button type="button" class="seg" aria-pressed={hl === 'none'} onclick={() => (picked = 'none')}>
          None
        </button>
        {#each platforms as p (p.id)}
          <button type="button" class="seg" aria-pressed={hl === p.id} onclick={() => (picked = p.id)}>
            {p.label}
          </button>
        {/each}
      </div>
    </div>
    <div class="legend small mut">
      <span><span class="mk y" aria-hidden="true">✓</span> Available</span>
      <span><span class="mk s">Soon</span> Coming soon</span>
      <span><span class="mk n" aria-hidden="true">–</span> Not on this platform</span>
    </div>
    <nav class="chips" aria-label="Feature areas">
      {#each areas as a (a.id)}
        <a href="#{a.id}" class="chip">{a.title}</a>
      {/each}
    </nav>
  </div>

  {#each areas as area (area.id)}
    <section id={area.id} class="area" aria-labelledby="{area.id}-h">
      <div class="ahead">
        <h2 id="{area.id}-h">
          {#if areaIcon[area.id]}<span class="ai">
              <TypeIcon name={areaIcon[area.id]!} size={26} />
            </span>{/if}{area.title}
        </h2>
        <p class="mut">{area.text}</p>
      </div>
      <!-- A wide table that scrolls sideways: it must be reachable from the keyboard. -->
      <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
      <div class="scroll" role="region" aria-label="{area.title}: features by app" tabindex="0">
        <table class="ft">
          <thead>
            <tr>
              <th scope="col" class="fcol"><span class="visually-hidden">Feature</span></th>
              {#each cols as p (p.id)}
                <th scope="col" class="st" class:on={hl === p.id}>{p.label}</th>
              {/each}
            </tr>
          </thead>
          <tbody>
            {#each area.features as f (f.id)}
              <tr>
                <th scope="row" class="fcol">
                  <div class="fw">
                    <span class="nm">{f.name}</span>
                    <span class="tx">{f.text}</span>
                    {#if f.note}<span class="note">{f.note}</span>{/if}
                  </div>
                </th>
                {#each cols as p (p.id)}
                  {@const s = statusOn(f, p.id)}
                  <td class="st" class:on={hl === p.id}>
                    {#if s === 'available'}
                      <span class="mk y" aria-hidden="true">✓</span>
                    {:else if s === 'soon'}
                      <span class="mk s" aria-hidden="true">Soon</span>
                    {:else}
                      <span class="mk n" aria-hidden="true">–</span>
                    {/if}
                    <span class="visually-hidden">{statusLabels[s]}</span>
                  </td>
                {/each}
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    </section>
  {/each}

  <div class="ready">
    <div>
      <h2>Ready for a good time?</h2>
      <p class="mut">Free on iPhone, iPad, Android, Android TV and desktop (Mac, Windows and Linux).</p>
    </div>
    <a class="btn btn-primary btn-lg" href="/download">Get Yorin</a>
  </div>
</div>

<style>
  .page {
    padding-top: 56px;
    padding-bottom: 88px;
  }
  .mut {
    color: var(--color-mut);
  }
  .small {
    font-size: 15px;
  }
  .intro {
    display: flex;
    flex-direction: column;
    gap: 20px;
  }
  h1 {
    font-size: clamp(44px, 6vw, 80px);
    letter-spacing: -0.04em;
    max-width: 14ch;
  }
  .lede {
    font-size: 19px;
    color: var(--color-mut);
    max-width: 58ch;
  }
  .hl {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px 14px;
  }
  .hl-btns {
    display: flex;
    flex-wrap: wrap;
    gap: 4px;
  }
  .legend {
    display: flex;
    flex-wrap: wrap;
    gap: 8px 20px;
  }
  .chips {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }
  .chip {
    height: auto;
    min-height: 40px;
    padding: 0 16px;
    background: transparent;
    border-color: var(--color-line);
    font-size: 15px;
    font-weight: 400;
  }
  .chip:hover {
    border-color: var(--color-text);
  }
  .area {
    padding-top: 48px;
    display: flex;
    flex-direction: column;
    gap: 16px;
  }
  .ahead {
    display: flex;
    flex-wrap: wrap;
    gap: 4px 20px;
    align-items: baseline;
  }
  .ahead h2 {
    display: flex;
    align-items: center;
    gap: 12px;
    font-size: 30px;
    letter-spacing: -0.025em;
  }
  .ai {
    display: grid;
    place-items: center;
    width: 40px;
    height: 40px;
    border-radius: 12px;
    color: var(--color-accent-text);
    background: var(--color-primary-soft);
  }
  .scroll {
    position: relative;
    overflow-x: auto;
    border: 1px solid var(--color-line);
    border-radius: 20px;
    background: var(--color-card-solid);
  }
  .ft {
    width: 100%;
    min-width: 760px;
    border-collapse: separate;
    border-spacing: 0;
    font-size: 15px;
  }
  .ft th,
  .ft td {
    padding: 14px 12px;
    border-bottom: 1px solid var(--color-line);
    text-align: left;
    vertical-align: top;
  }
  .ft thead th {
    font-size: 13px;
    font-weight: 600;
    color: var(--color-mut);
    vertical-align: bottom;
  }
  .ft tbody tr:last-child th,
  .ft tbody tr:last-child td {
    border-bottom: 0;
  }
  .ft .st {
    width: 9%;
    text-align: center;
  }
  .fcol {
    width: 46%;
    font-weight: 400;
  }
  .fw {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .nm {
    font-weight: 600;
    font-size: 16px;
  }
  .tx {
    color: var(--color-mut);
  }
  .note {
    font-size: 14px;
    color: var(--color-mut);
    font-style: italic;
  }
  .on {
    background: color-mix(in srgb, var(--color-primary) 14%, transparent);
  }
  .mk.y {
    color: var(--color-ok);
    font-weight: 700;
    font-size: 18px;
  }
  .mk.s {
    display: inline-block;
    font-size: 12px;
    font-weight: 600;
    color: var(--color-soon);
    border: 1px solid currentColor;
    border-radius: 99px;
    padding: 1px 8px;
  }
  .mk.n {
    color: var(--color-mut);
  }
  .ready {
    margin-top: 72px;
    padding: 40px;
    border-radius: 32px;
    background: var(--color-bg-2);
    display: flex;
    flex-wrap: wrap;
    gap: 20px;
    align-items: center;
    justify-content: space-between;
  }
  .ready h2 {
    font-size: 32px;
    margin-bottom: 6px;
  }
  .btn-lg {
    --btn-h: 56px;
    padding: 0 30px;
  }
  @media (max-width: 760px) {
    /* Keep the feature name on screen while the table scrolls sideways. */
    .fcol {
      position: sticky;
      left: 0;
      z-index: 1;
      min-width: 220px;
      background: var(--color-card-solid);
      box-shadow: 1px 0 0 var(--color-line);
    }
    .ft .st {
      min-width: 84px;
    }
  }
</style>
