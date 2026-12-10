<script lang="ts">
  import CrescentO from '$lib/brand/CrescentO.svelte';
  import PhoneFrame from '$lib/components/PhoneFrame.svelte';
  import Shot from '$lib/components/Shot.svelte';
  import TypeIcon, { type TypeName } from '$lib/components/TypeIcon.svelte';
  import DeviceIcon from '$lib/components/DeviceIcon.svelte';
  import Seo from '$lib/components/Seo.svelte';
  import Showcase from '$lib/components/Showcase.svelte';
  import { device, groupOf } from '$lib/device.svelte.ts';
  import { deviceIcons, groupNames, groups, otherFiles } from '$lib/downloads.ts';
  import { site } from '$lib/site.ts';

  let { data } = $props();

  const ctaLabel = $derived.by(() => {
    const g = device.ready ? groupOf(device.key) : null;
    if (!g) return 'Download Yorin';
    return `Download for ${device.key === 'ipad' ? 'iPad' : g === 'iphone' ? 'iPhone' : groupNames[g]}`;
  });

  // The constellation: six kinds orbit the crescent. Each links to the showcase with its section picked.
  type Kind = {
    icon: TypeName;
    label: string;
    section: 'manga' | 'anime' | 'movies' | 'novels';
    /** Tile colour in the dark theme and in the light one. */
    c: string;
    cl: string;
  };
  const kinds: Kind[] = [
    { icon: 'manga', label: 'Manga', section: 'manga', c: 'var(--mode-manga)', cl: '#3436a0' },
    { icon: 'manhwa', label: 'Manhwa', section: 'manga', c: '#8f94ff', cl: '#4a4fc2' },
    { icon: 'anime', label: 'Anime', section: 'anime', c: 'var(--mode-anime)', cl: '#c4113a' },
    { icon: 'movie', label: 'Movies', section: 'movies', c: 'var(--mode-movies)', cl: '#9a4d00' },
    { icon: 'tv', label: 'TV shows', section: 'movies', c: '#5cc8e8', cl: '#0b6e8a' },
    { icon: 'novel', label: 'Books', section: 'novels', c: 'var(--mode-novels)', cl: '#8a5200' },
  ];
  const PERIOD = 150;
  const orbs = kinds.map((k, i) => {
    const a0 = -90 + i * 60;
    return { ...k, a0, delay: (((a0 + 360) % 360) / 360) * PERIOD };
  });
  function pick(section: Kind['section']) {
    window.dispatchEvent(new CustomEvent('yorin:section', { detail: section }));
  }

  const sections: {
    name: string;
    icon: TypeName;
    color: string;
    line: string;
    facts: string[];
  }[] = [
    {
      name: 'Manga',
      icon: 'manga',
      color: 'var(--mode-manga)',
      line: 'Follow ongoing series and get new chapters first thing. Paged, long strip or two pages side by side.',
      facts: [
        'New chapters in your Updates feed',
        'Downloads for offline reading',
        'Move to another source, keep your progress',
      ],
    },
    {
      name: 'Anime',
      icon: 'anime',
      color: 'var(--mode-anime)',
      line: 'Seasonal charts, an airing schedule and a player made for binge nights.',
      facts: ['Sub or dub in one tap', 'Skip intro and outro', 'Next episode plays by itself'],
    },
    {
      name: 'Movies & TV',
      icon: 'movie',
      color: 'var(--mode-movies)',
      line: 'See what is trending, follow your shows and watch from the services and servers you add.',
      facts: ['Seasons and episodes for every show', 'Picture in picture', 'Watch offline'],
    },
    {
      name: 'Books',
      icon: 'novel',
      color: 'var(--mode-novels)',
      line: 'Web novels, light novels, your own EPUBs and public-domain classics, in a calm reader.',
      facts: [
        'Your font, size, spacing and paper',
        'Project Gutenberg classics',
        'New chapters with the rest of your library',
      ],
    },
  ];

  const pattern = '0112121101221222122121221222212221222';
  const streak = [...pattern].map(Number);

  const trackers = ['AniList', 'MyAnimeList', 'Kitsu', 'MangaUpdates', 'Trakt', 'Simkl', 'Hardcover'];

  const platformCards: { g: (typeof groups)[number]; name?: string; how: string }[] = [
    { g: 'iphone', how: 'Installed with SideStore, free. Updates arrive in the app.' },
    { g: 'android', how: 'One APK. Follow updates with Obtainium if you like.' },
    { g: 'androidtv', how: 'A home screen built for the remote.' },
    {
      g: 'mac',
      name: 'Desktop',
      how: 'Mac (Apple Silicon and Intel), Windows 10 and 11, and Linux (AppImage or .deb). Updates itself.',
    },
  ];

  const steps = [
    { t: 'Install Yorin', d: 'On as many devices as you like. It is free, and it keeps itself up to date.' },
    {
      t: 'Add what you like',
      d: 'Add a repository, the add-ons you already use, your own server or the files on your device. You choose every source.',
    },
    { t: 'Read, watch, track', d: 'Progress follows you to your other devices and to your trackers.' },
  ];

  const faq = [
    {
      q: 'Is Yorin really free?',
      a: 'Yes. There is no price and no subscription, and Yorin is open source: every line of the apps is on GitHub.',
    },
    {
      q: 'Where do the manga, shows and books come from?',
      a: 'From the sources you choose. Yorin ships with none: you add repositories, add-ons, your own servers or your own files, and Yorin reads from them. Public-domain classics from Project Gutenberg are there too.',
    },
    {
      q: 'Do I need an account?',
      a: 'No. Everything works without one. A Yorin account is optional: it syncs your library and progress and sets up a new device for you. Folder sync through Dropbox, OneDrive or iCloud Drive needs no account at all.',
    },
    {
      q: 'Why SideStore on iPhone?',
      a: 'Yorin is not in the App Store. SideStore installs it with your own Apple ID; with a free Apple ID it refreshes the app every 7 days, in the background.',
    },
    {
      q: 'Can I bring my library from another app?',
      a: 'Yes. Yorin restores backups from Mihon and Aniyomi, and it can build your library from your AniList, MyAnimeList or Trakt lists.',
    },
    {
      q: 'Android warns me before installing. Is that normal?',
      a: 'Play Protect may warn about any app from outside Google Play. Every Yorin release is signed with the same key, so you can choose to install anyway.',
    },
  ];

  // Stable public JSON-LD for search engines; no user data.
  const jsonLd = JSON.stringify({
    '@context': 'https://schema.org',
    '@type': 'SoftwareApplication',
    name: site.name,
    alternateName: site.kana,
    description: site.description,
    url: site.origin,
    applicationCategory: 'MultimediaApplication',
    operatingSystem: 'iOS 17+, Android 8.0+, Android TV, macOS 12+, Windows 10, Windows 11, Linux',
    offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
    license: 'https://www.apache.org/licenses/LICENSE-2.0',
    image: `${site.origin}/og.png`,
  }).replace(/</g, '\\u003c');
  const faqLd = JSON.stringify({
    '@context': 'https://schema.org',
    '@type': 'FAQPage',
    mainEntity: faq.map((f) => ({
      '@type': 'Question',
      name: f.q,
      acceptedAnswer: { '@type': 'Answer', text: f.a },
    })),
  }).replace(/</g, '\\u003c');
</script>

<Seo path="/" />
<svelte:head>
  <!-- eslint-disable-next-line svelte/no-at-html-tags -- static JSON built above, `<` escaped -->
  {@html `<script type="application/ld+json">${jsonLd}</script>`}
  <!-- eslint-disable-next-line svelte/no-at-html-tags -- static JSON built above, `<` escaped -->
  {@html `<script type="application/ld+json">${faqLd}</script>`}
</svelte:head>

<!-- Hero -->
<section class="container hero-sec" aria-labelledby="hero-h">
  <div class="hero">
    <div class="hero-copy">
      <p class="kana"><span lang="ja">夜輪</span> · YOH-rin</p>
      <h1 id="hero-h">Yorin: For a good time.</h1>
      <p class="hero-lede">
        Manga, anime, movies &amp; TV, and books in one calm app. Free for everyone, on every screen you own.
      </p>
      <div class="cta">
        <a class="btn btn-primary btn-lg" href="/download">
          <svg
            width="20"
            height="20"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="2.2"
            stroke-linecap="round"
            stroke-linejoin="round"
            aria-hidden="true"
          >
            <path d="M12 4v11M7 10l5 5 5-5M5 20h14" />
          </svg>
          {ctaLabel}
        </a>
        <a class="btn btn-ghost btn-lg" href="#showcase">See it on your device</a>
      </div>
      <ul class="types" aria-label="What Yorin is for">
        {#each [{ n: 'manga', l: 'Manga' }, { n: 'anime', l: 'Anime' }, { n: 'movie', l: 'Movies' }, { n: 'tv', l: 'TV shows' }, { n: 'novel', l: 'Books' }] as t (t.n)}
          <li><TypeIcon name={t.n as TypeName} size={18} />{t.l}</li>
        {/each}
      </ul>
      <p class="fine">
        Free and open source · No account needed · iPhone, iPad, Android, Android TV and desktop (Mac,
        Windows, Linux)
      </p>
    </div>
    <div
      class="orbit"
      role="group"
      aria-label="What Yorin holds: manga, manhwa, anime, movies, TV shows and books"
    >
      <div class="o-glow"></div>
      <div class="o-ring"></div>
      <div class="o-ring o-ring2"></div>
      <div class="o-mark"><CrescentO size={200} label="" /></div>
      {#each orbs as o (o.label)}
        <div class="orb" style="--a0:{o.a0}deg;--c:{o.c};--cl:{o.cl};animation-delay:-{o.delay.toFixed(2)}s">
          <span class="line" aria-hidden="true"></span>
          <a
            class="kind"
            href="#showcase"
            aria-label="{o.label}: see it in the {o.section === 'movies'
              ? 'movies and TV'
              : o.section} library on your device"
            onclick={() => pick(o.section)}
          >
            <span class="glass"><TypeIcon name={o.icon} size={48} stroke={1.9} /></span>
            <span class="lab">{o.label}</span>
          </a>
        </div>
      {/each}
    </div>
  </div>
</section>

<!-- Four libraries -->
<section class="band" aria-labelledby="sec-h">
  <div class="container stack">
    <div class="head">
      <p class="eyebrow">Four libraries</p>
      <h2 id="sec-h" class="h2">Whatever you're into, it's here.</h2>
      <p class="lede">
        Each with its own colour, its own reader or player, and the same calm look everywhere.
      </p>
    </div>
    <div class="g4">
      {#each sections as s (s.name)}
        <article class="tile sec-card" style:--c={s.color}>
          <div class="vis">
            <span class="vis-icon">
              <TypeIcon name={s.icon} size={92} stroke={1.2} />
            </span>
          </div>
          <h3><span class="ti"><TypeIcon name={s.icon} size={22} /></span>{s.name}</h3>
          <p class="mut">{s.line}</p>
          <ul class="facts">
            {#each s.facts as f (f)}
              <li>
                <svg
                  width="14"
                  height="14"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="3"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                  aria-hidden="true"
                >
                  <path d="M5 12l5 5 9-10" />
                </svg>{f}
              </li>
            {/each}
          </ul>
        </article>
      {/each}
    </div>
  </div>
</section>

<!-- Showcase -->
<section id="showcase" class="show" aria-labelledby="show-h">
  <div class="container stack">
    <div class="head center">
      <p class="eyebrow">On your device</p>
      <h2 id="show-h" class="h2">See it on your device.</h2>
      <p class="lede">Pick a section, a device and a screen. We started with the one you're holding.</p>
    </div>
    <Showcase />
  </div>
</section>

<!-- Highlights -->
<section class="band" aria-labelledby="hl-h">
  <div class="container stack">
    <div class="head">
      <p class="eyebrow">Across your devices</p>
      <h2 id="hl-h" class="h2">Pick up anywhere, right where you stopped.</h2>
    </div>
    <div class="bento">
      <article class="tile s4 setup">
        <div class="copy">
          <h3>One account sets up every new device.</h3>
          <p class="mut">
            Sign in by scanning a QR code on your new phone, TV or computer. Yorin brings your library,
            progress, repositories, sources, add-ons, servers and plugins along. Skip any row on one device
            with Don't set up here.
          </p>
          <p class="small mut">
            Optional. Everything works without an account, and folder sync works without one too.
          </p>
        </div>
        <figure class="cap">
          <Shot name="desktop-setup" sizes="(min-width: 980px) 480px, 90vw" />
        </figure>
      </article>

      <article class="tile s2">
        <figure class="cap">
          <Shot name="desktop-continue" sizes="(min-width: 980px) 330px, 90vw" />
        </figure>
        <h3>Continue on</h3>
        <p class="mut">
          Stop on your phone at 14:32 and your TV or laptop offers 14:32. Pages and chapters work the same
          way.
        </p>
      </article>

      <article class="tile s2">
        <div class="mr">
          <div class="mr-phone">
            <PhoneFrame peek><Shot name="android-reader-paged" sizes="170px" /></PhoneFrame>
          </div>
        </div>
        <h3>Minimal reader, your way</h3>
        <p class="mut">
          Just the page. Put the slider on the left, right or bottom, set its height and pick up to three
          buttons.
        </p>
        <p class="only"><TypeIcon name="manga" size={16} />iPhone and Android only</p>
      </article>

      <article class="tile s2">
        <div
          class="habits"
          role="img"
          aria-label="Reading habits: 3 of 4 chapters read today, and a streak of days"
        >
          <div class="goal">
            <div class="goal-in">
              <span><strong>3/4</strong><br /><span class="tiny mut">today</span></span>
            </div>
          </div>
          <div class="streak">
            {#each streak as lv, i (i)}<span class="sq" data-lv={lv}></span>{/each}
          </div>
        </div>
        <h3>Reading habits</h3>
        <p class="mut">
          A daily goal from your Binge queue, streaks, a nudge at the end of a chapter, and an optional
          reading lock with a PIN.
        </p>
      </article>

      <article class="tile s2">
        <div class="trk">
          {#each trackers as t (t)}
            <span class="tchip">
              <svg
                width="13"
                height="13"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="3"
                stroke-linecap="round"
                stroke-linejoin="round"
                aria-hidden="true"
              >
                <path d="M5 12l5 5 9-10" />
              </svg>{t}
            </span>
          {/each}
        </div>
        <h3>Trackers, kept up to date</h3>
        <p class="mut">
          Progress and scores update as you read and watch, and finished episodes are retried if you were
          offline. Build your library from your lists in one go.
        </p>
      </article>
    </div>
  </div>
</section>

<!-- Platforms -->
<section class="plat" aria-labelledby="pl-h">
  <div class="container stack">
    <div class="head-row">
      <div class="head">
        <p class="eyebrow">Platforms</p>
        <h2 id="pl-h" class="h2">On every screen you own.</h2>
      </div>
      <a class="btn btn-primary" href="/download">Get Yorin</a>
    </div>
    <div class="g3">
      {#each platformCards as p (p.g)}
        <div class="pcard">
          <span class="pico"><DeviceIcon d={deviceIcons[p.g]} size={24} /></span>
          <div class="ptext">
            <strong>{p.name ?? groupNames[p.g]}</strong>
            <span class="mut">{p.how}</span>
            <code>
              {p.name ? '.dmg · .exe · .AppImage · .deb' : otherFiles(p.g, data.downloads)[0]?.file}
            </code>
          </div>
        </div>
      {/each}
    </div>
  </div>
</section>

<!-- How it works and FAQ -->
<section id="faq" class="band faq-sec" aria-labelledby="how-h">
  <div class="container faq-grid">
    <div class="stack" style="gap: 28px">
      <div class="head">
        <p class="eyebrow">How it works</p>
        <h2 id="how-h" class="h2">Three steps, no fuss.</h2>
      </div>
      <ol class="steps">
        {#each steps as st, i (st.t)}
          <li>
            <span class="num">{i + 1}</span>
            <div>
              <strong>{st.t}</strong>
              <p class="mut">{st.d}</p>
            </div>
          </li>
        {/each}
      </ol>
      <p class="callout mut">
        Yorin ships no content. What you read and watch comes from the sources, servers and files you choose
        to add.
      </p>
    </div>
    <div class="faq">
      <div class="head" style="margin-bottom: 8px">
        <p class="eyebrow">Questions</p>
      </div>
      {#each faq as q (q.q)}
        <details>
          <summary>{q.q}</summary>
          <p class="mut">{q.a}</p>
        </details>
      {/each}
    </div>
  </div>
</section>

<!-- End -->
<section class="end" aria-labelledby="end-h">
  <div class="container center" style="gap: 22px">
    <h2 id="end-h">Tonight's plans: sorted.</h2>
    <p class="mut" style="max-width: 44ch">
      Free on iPhone, iPad, Android, Android TV and desktop (Mac, Windows, Linux).
    </p>
    <a class="btn btn-primary btn-lg" href="/download">{ctaLabel}</a>
  </div>
</section>

<style>
  .stack {
    display: flex;
    flex-direction: column;
    gap: clamp(28px, 4vw, 44px);
  }
  .head {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .head.center,
  .center {
    align-items: center;
    text-align: center;
  }
  .center {
    display: flex;
    flex-direction: column;
  }
  .lede {
    color: var(--color-mut);
    font-size: 18px;
    max-width: 52ch;
  }
  .mut {
    color: var(--color-mut);
  }
  .small {
    font-size: 15px;
  }
  .tiny {
    font-size: 12px;
  }
  .h2 {
    font-size: clamp(30px, 3.6vw, 46px);
    letter-spacing: -0.03em;
    line-height: 1.08;
    max-width: 20ch;
  }
  h3 {
    font-size: 22px;
    letter-spacing: -0.02em;
    line-height: 1.15;
  }
  .btn-lg {
    --btn-h: 56px;
    padding: 0 28px;
    font-size: 17px;
  }
  .band {
    background: var(--color-bg-2);
    border-block: 1px solid var(--color-line);
    padding: var(--section-y) 0;
  }
  .head-row {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: end;
    gap: 16px;
  }
  .tile {
    background: var(--color-card-solid);
    border: 1px solid var(--color-line);
    border-radius: 24px;
    padding: 28px;
    display: flex;
    flex-direction: column;
    gap: 14px;
    box-shadow:
      inset 0 1px 0 rgb(255 255 255 / 0.04),
      0 24px 40px -30px rgb(0 0 0 / 0.55);
  }

  /* Hero */
  .hero-sec {
    padding-top: clamp(40px, 6vw, 72px);
    padding-bottom: clamp(56px, 8vw, 96px);
  }
  .hero {
    display: grid;
    grid-template-columns: minmax(0, 5fr) minmax(0, 6fr);
    gap: 40px;
    align-items: center;
  }
  .hero-copy {
    display: flex;
    flex-direction: column;
    gap: 24px;
  }
  .kana {
    font-size: 15px;
    font-weight: 500;
    letter-spacing: 0.08em;
    color: var(--color-accent-text);
  }
  h1 {
    font-size: clamp(48px, 6.2vw, 84px);
    font-weight: 650;
    letter-spacing: -0.045em;
    line-height: 0.98;
  }
  .hero-lede {
    font-size: clamp(18px, 1.6vw, 21px);
    color: var(--color-mut);
    max-width: 34ch;
  }
  .cta {
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
    align-items: center;
  }
  .types {
    display: flex;
    flex-wrap: wrap;
    gap: 8px 18px;
    list-style: none;
    font-size: 15px;
    font-weight: 500;
  }
  .types li {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    color: var(--color-text);
  }
  .types :global(svg) {
    color: var(--color-accent-text);
  }
  .fine {
    font-size: 14px;
    color: var(--color-mut);
  }
  /* The constellation: tiles orbit an ellipse; --a is the angle, animated, so position, depth and line follow. */
  .orbit {
    --rx: 38cqw;
    --ry: 27cqw;
    --s: clamp(54px, 13.5cqw, 86px);
    position: relative;
    container-type: inline-size;
    width: 100%;
    max-width: 640px;
    aspect-ratio: 8 / 7;
    justify-self: center;
  }
  .o-glow {
    position: absolute;
    inset: 14% 6%;
    border-radius: 50%;
    background: radial-gradient(
      closest-side,
      color-mix(in srgb, var(--color-primary) 14%, transparent),
      transparent
    );
  }
  .o-ring {
    position: absolute;
    left: 50%;
    top: 50%;
    width: calc(var(--rx) * 2);
    height: calc(var(--ry) * 2);
    transform: translate(-50%, -50%);
    border-radius: 50%;
    border: 1px solid color-mix(in srgb, var(--color-text) 14%, transparent);
  }
  .o-ring2 {
    width: calc(var(--rx) * 2 + 7cqw);
    height: calc(var(--ry) * 2 + 7cqw);
    border-color: color-mix(in srgb, var(--color-text) 7%, transparent);
  }
  .o-mark {
    position: absolute;
    left: 50%;
    top: 50%;
    width: 27cqw;
    height: 27cqw;
    transform: translate(-50%, -50%);
    z-index: 5;
  }
  .o-mark :global(svg) {
    width: 100%;
    height: 100%;
    filter: drop-shadow(0 18px 28px rgb(0 0 0 / 0.35));
  }
  .orb {
    --x: calc(var(--rx) * cos(var(--a)));
    --y: calc(var(--ry) * sin(var(--a)));
    --a: var(--a0);
    position: absolute;
    left: 50%;
    top: 50%;
    width: 0;
    height: 0;
    z-index: calc(5 + 4 * sin(var(--a)));
    animation: orbit 150s linear infinite;
  }
  @keyframes orbit {
    from {
      --a: 0deg;
    }
    to {
      --a: 360deg;
    }
  }
  .line {
    position: absolute;
    left: 0;
    top: 0;
    height: 0;
    width: hypot(var(--x), var(--y));
    transform-origin: 0 0;
    transform: rotate(atan2(var(--y), var(--x)));
    border-top: 1.5px dotted color-mix(in srgb, var(--color-text) 22%, transparent);
    -webkit-mask-image: linear-gradient(90deg, transparent 15cqw, #000 19cqw);
    mask-image: linear-gradient(90deg, transparent 15cqw, #000 19cqw);
    transition: border-color 0.2s;
  }
  .orb:has(.kind:hover) .line,
  .orb:has(.kind:focus-visible) .line {
    border-top-color: color-mix(in srgb, var(--color-text) 55%, transparent);
  }
  .kind {
    position: absolute;
    left: calc(var(--s) / -2);
    top: calc(var(--s) / -2);
    width: var(--s);
    display: block;
    text-decoration: none;
    color: var(--color-text);
    transform: translate(var(--x), var(--y)) scale(calc(0.94 + 0.08 * sin(var(--a))));
    opacity: calc(0.84 + 0.16 * sin(var(--a)));
    outline: none;
  }
  .glass {
    display: grid;
    place-items: center;
    width: var(--s);
    height: var(--s);
    border-radius: 28%;
    color: #f6f1e6;
    background: linear-gradient(
      150deg,
      color-mix(in srgb, var(--c) 36%, #1e1f55),
      color-mix(in srgb, var(--c) 9%, #121338)
    );
    box-shadow:
      inset 0 0 0 1px rgb(255 255 255 / 0.14),
      inset 0 1px 0 rgb(255 255 255 / 0.22),
      0 16px 26px -12px rgb(0 0 0 / 0.55);
    transition:
      transform 0.25s ease,
      box-shadow 0.25s ease;
  }
  .glass :global(svg) {
    width: 52%;
    height: 52%;
  }
  .lab {
    position: absolute;
    top: calc(100% + 8px);
    left: 50%;
    transform: translateX(-50%);
    white-space: nowrap;
    font-size: clamp(11px, 2.9cqw, 14px);
    font-weight: 600;
    color: var(--color-mut);
  }
  .kind:hover,
  .kind:focus-visible {
    opacity: 1;
  }
  .kind:hover .glass,
  .kind:focus-visible .glass {
    transform: translateY(-5px);
    box-shadow:
      inset 0 0 0 1px rgb(255 255 255 / 0.26),
      inset 0 1px 0 rgb(255 255 255 / 0.3),
      0 22px 30px -12px rgb(0 0 0 / 0.6);
  }
  .kind:focus-visible .glass {
    outline: 2px solid var(--color-accent-text);
    outline-offset: 3px;
  }
  .kind:hover .lab,
  .kind:focus-visible .lab {
    color: var(--color-text);
  }
  .orbit:has(.kind:hover) .orb,
  .orbit:has(.kind:focus-visible) .orb {
    animation-play-state: paused;
  }
  :global(:root[data-theme='light']) .glass {
    color: var(--cl);
    background: linear-gradient(150deg, color-mix(in srgb, var(--cl) 16%, #fff), #fff);
    box-shadow:
      inset 0 0 0 1px color-mix(in srgb, var(--cl) 22%, transparent),
      0 16px 26px -14px rgb(30 31 85 / 0.35);
  }
  @media (prefers-color-scheme: light) {
    :global(:root:not([data-theme='dark'])) .glass {
      color: var(--cl);
      background: linear-gradient(150deg, color-mix(in srgb, var(--cl) 16%, #fff), #fff);
      box-shadow:
        inset 0 0 0 1px color-mix(in srgb, var(--cl) 22%, transparent),
        0 16px 26px -14px rgb(30 31 85 / 0.35);
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .orb {
      animation: none;
    }
  }
  @media (max-width: 520px) {
    .orbit {
      --rx: 39cqw;
      --ry: 26cqw;
      aspect-ratio: 1 / 0.9;
    }
  }

  /* Section cards */
  .g4 {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
    gap: 20px;
  }
  .sec-card {
    padding: 22px;
    gap: 14px;
  }
  .vis {
    position: relative;
    height: 176px;
    border-radius: 16px;
    overflow: hidden;
    background:
      radial-gradient(80% 90% at 50% 0%, color-mix(in srgb, var(--c) 22%, transparent), transparent 75%),
      color-mix(in srgb, var(--c) 6%, var(--color-bg));
    border: 1px solid color-mix(in srgb, var(--c) 22%, var(--color-line));
  }
  .vis-icon {
    position: absolute;
    inset: 0;
    display: grid;
    place-items: center;
    color: var(--c);
    opacity: 0.55;
  }
  .sec-card h3 {
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .ti {
    display: grid;
    place-items: center;
    width: 34px;
    height: 34px;
    border-radius: 10px;
    color: var(--c);
    background: color-mix(in srgb, var(--c) 14%, transparent);
  }
  .facts {
    list-style: none;
    display: flex;
    flex-direction: column;
    gap: 8px;
    font-size: 15px;
    margin-top: 2px;
  }
  .facts li {
    display: flex;
    gap: 10px;
    align-items: baseline;
  }
  .facts svg {
    flex: none;
    color: var(--c);
  }

  /* Showcase */
  .show {
    padding: var(--section-y) 0;
  }

  /* Highlights */
  .bento {
    display: grid;
    grid-template-columns: repeat(6, minmax(0, 1fr));
    gap: 20px;
  }
  .s4 {
    grid-column: span 4;
  }
  .s2 {
    grid-column: span 2;
  }
  .setup {
    padding: 32px;
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(0, 1.15fr);
    gap: 32px;
    align-items: center;
  }
  .setup h3 {
    font-size: 28px;
  }
  .copy {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .cap {
    margin: 0;
    overflow: hidden;
    border-radius: 14px;
    border: 1px solid var(--color-line);
    background: var(--color-bg);
  }
  .mr {
    display: flex;
    justify-content: center;
    padding: 4px 0 0;
    max-height: 190px;
    overflow: hidden;
    -webkit-mask-image: linear-gradient(#000 70%, transparent);
    mask-image: linear-gradient(#000 70%, transparent);
  }
  .mr-phone {
    width: 170px;
  }
  .only {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    align-self: flex-start;
    padding: 5px 12px 5px 10px;
    border-radius: 999px;
    border: 1px solid var(--color-line);
    font-size: 13px;
    font-weight: 600;
  }
  .habits {
    display: flex;
    gap: 18px;
    align-items: center;
    min-height: 104px;
  }
  .goal {
    position: relative;
    flex: none;
    width: 96px;
    height: 96px;
    border-radius: 50%;
    background: conic-gradient(var(--color-primary) 0 75%, var(--color-line) 75% 100%);
  }
  .goal-in {
    position: absolute;
    inset: 11px;
    border-radius: 50%;
    background: var(--color-card-solid);
    display: grid;
    place-items: center;
    text-align: center;
    line-height: 1.1;
  }
  .goal-in strong {
    font-size: 22px;
  }
  .streak {
    display: grid;
    grid-template-columns: repeat(7, 13px);
    gap: 4px;
  }
  .sq {
    width: 13px;
    height: 13px;
    border-radius: 4px;
    background: var(--color-primary);
  }
  .sq[data-lv='0'] {
    background: var(--color-line);
  }
  .sq[data-lv='1'] {
    background: color-mix(in srgb, var(--color-primary) 45%, transparent);
  }
  .trk {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    min-height: 104px;
    align-content: flex-start;
  }
  .tchip {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 7px 12px;
    border-radius: 999px;
    background: var(--color-bg);
    border: 1px solid var(--color-line);
    font-size: 14px;
    font-weight: 500;
  }
  .tchip svg {
    color: var(--color-ok);
  }

  /* Platforms */
  .plat {
    padding: var(--section-y) 0;
  }
  .g3 {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(280px, 1fr));
    gap: 20px;
  }
  .pcard {
    display: flex;
    gap: 16px;
    align-items: flex-start;
    padding: 22px;
    border-radius: 20px;
    border: 1px solid var(--color-line);
    background: var(--color-card-solid);
  }
  .pico {
    display: grid;
    place-items: center;
    flex: none;
    width: 48px;
    height: 48px;
    border-radius: 14px;
    background: var(--color-bg-2);
  }
  .ptext {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }
  .ptext strong {
    font-size: 18px;
  }
  .ptext span {
    font-size: 15px;
  }
  .ptext code {
    padding: 0;
    background: none;
    font-size: 13px;
    color: var(--color-mut);
  }

  /* How it works and FAQ */
  .faq-grid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(320px, 1fr));
    gap: 56px;
  }
  .steps {
    list-style: none;
    display: flex;
    flex-direction: column;
    gap: 22px;
  }
  .steps li {
    display: flex;
    gap: 18px;
  }
  .num {
    display: grid;
    place-items: center;
    flex: none;
    width: 40px;
    height: 40px;
    border-radius: 50%;
    background: var(--color-primary);
    color: var(--color-on-primary);
    font-weight: 700;
  }
  .steps strong {
    font-size: 19px;
  }
  .steps p {
    margin-top: 4px;
  }
  .callout {
    padding: 18px 20px;
    border-radius: 16px;
    border: 1px solid var(--color-line);
    font-size: 15px;
  }
  .faq details {
    border-top: 1px solid var(--color-line);
    padding: 16px 0;
  }
  .faq details:last-child {
    border-bottom: 1px solid var(--color-line);
  }
  .faq summary {
    cursor: pointer;
    font-weight: 600;
    font-size: 18px;
    min-height: 32px;
  }
  .faq p {
    margin-top: 10px;
    max-width: 68ch;
  }
  .end {
    padding: calc(var(--section-y) * 1.1) 0;
    text-align: center;
  }
  .end h2 {
    font-size: clamp(38px, 5vw, 64px);
    letter-spacing: -0.04em;
  }

  @media (max-width: 980px) {
    .setup {
      grid-template-columns: minmax(0, 1fr);
    }
    .hero {
      grid-template-columns: minmax(0, 1fr);
    }
    .bento > * {
      grid-column: 1 / -1;
    }
  }
  @media (max-width: 520px) {
    .habits {
      flex-direction: column;
      align-items: flex-start;
    }
    .setup {
      padding: 24px;
    }
  }
</style>
