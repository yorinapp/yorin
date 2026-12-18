<script lang="ts">
  import DeviceIcon from '$lib/components/DeviceIcon.svelte';
  import QrCode from '$lib/components/QrCode.svelte';
  import Seo from '$lib/components/Seo.svelte';
  import { device, groupOf, type DeviceGroup, type DeviceKey } from '$lib/device.svelte.ts';
  import {
    deviceCard,
    deviceIcons,
    deviceSentence,
    groupNames,
    groups,
    keyForGroup,
    latestLine,
    otherCards,
  } from '$lib/downloads.ts';
  import { links, site } from '$lib/site.ts';

  let { data } = $props();

  // "Show the install steps" on another platform's card, or a link like /download#iphone, overrides the detected device.
  let pick = $state<DeviceKey | null>(null);
  let othersOpen = $state(false);

  const detected = $derived<DeviceKey>(device.ready ? device.key : 'unknown');
  const key = $derived<DeviceKey>(pick ?? detected);
  const known = $derived(key !== 'unknown');
  const card = $derived(key === 'unknown' ? null : deviceCard(key, data.downloads));
  const group = $derived(groupOf(key));
  // Without a known device nothing is hidden: every platform is listed, so the page works without JavaScript too.
  const showOthers = $derived(!known || othersOpen);
  const others = $derived(otherCards(known ? group : null, data.downloads));
  const onComputer = $derived(group === 'mac' || group === 'windows' || group === 'linux' || !known);

  const detectLine = $derived(
    pick && pick !== detected
      ? `Showing the steps for ${deviceSentence[pick as Exclude<DeviceKey, 'unknown'>]}.`
      : known
        ? `Looks like you are on ${deviceSentence[key as Exclude<DeviceKey, 'unknown'>]}. Here is your download.`
        : 'Free on every device. Pick yours below.',
  );

  function show(g: DeviceGroup) {
    pick = keyForGroup[g];
    othersOpen = false;
    window.scrollTo({
      top: 0,
      behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
    });
  }
  function fromHash() {
    const h = location.hash.slice(1);
    if ((groups as string[]).includes(h)) {
      pick = keyForGroup[h as DeviceGroup];
      othersOpen = false;
    }
  }
  $effect(() => {
    fromHash();
    window.addEventListener('hashchange', fromHash);
    return () => window.removeEventListener('hashchange', fromHash);
  });

  const releaseLinks = [
    { label: 'iPhone and iPad', href: links.iosReleases },
    { label: 'Android and Android TV', href: links.androidReleases },
    { label: 'Mac, Windows and Linux', href: links.desktopReleases },
  ];
</script>

<Seo
  title="Download"
  path="/download"
  description="Download Yorin for iPhone (SideStore), Android phones and TVs (APK, Obtainium), Mac, Windows and Linux. Free, no account needed."
  image="/og-download.png"
  imageAlt="Yorin download card: Yorin for iPhone, Android, Mac, Windows and Linux"
/>

<div class="container page">
  <section class="head" aria-labelledby="dl-h">
    <div class="row">
      <div class="title">
        <h1 id="dl-h">Get Yorin.</h1>
        <p class="detect" aria-live="polite">{detectLine}</p>
      </div>
      <p class="latest">{latestLine(data.downloads)}</p>
    </div>

    {#if card}
      <article class="big" aria-labelledby="pick-h">
        <div class="main">
          <div class="left">
            <div class="who">
              <span class="pic"><DeviceIcon d={deviceIcons[card.group]} size={28} stroke={1.8} /></span>
              <span class="mut">{card.kicker}</span>
            </div>
            <h2 id="pick-h">{card.title}</h2>
            <p class="mut lead">{card.lead}</p>
            <div class="actions">
              {#each card.actions as a (a.label)}
                <a
                  class="action"
                  class:primary={a.primary}
                  href={a.href}
                  rel={a.href.startsWith('http') ? 'noopener' : undefined}
                >
                  <span class="al">
                    <span class="at">{a.label}</span>
                    <span class="af">{a.file}</span>
                  </span>
                  <svg
                    width="22"
                    height="22"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    stroke-width="2.3"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                    aria-hidden="true"
                  >
                    <path d="M12 4v11M7 10l5 5 5-5M5 20h14" />
                  </svg>
                </a>
              {/each}
            </div>
            {#if card.help}<p class="help">{card.help}</p>{/if}
          </div>
          <div class="right">
            <h3 id="steps">{card.stepsTitle}</h3>
            <ol class="steps">
              {#each card.steps as s, i (s.text)}
                <li>
                  <span class="num">{i + 1}</span>
                  <div class="st">
                    <span>{s.text}</span>
                    {#if s.code}<code class="block">{s.code}</code>{/if}
                  </div>
                </li>
              {/each}
            </ol>
            {#each card.notes as n (n)}<p class="note">{n}</p>{/each}
          </div>
        </div>
      </article>
    {:else}
      <article class="big unknown" aria-labelledby="unk-h">
        <h2 id="unk-h">Which device is it for?</h2>
        <p class="mut">
          We couldn't tell what you're using, so here's everything. Pick a device to see its file and the
          steps.
        </p>
        <div class="chooser">
          {#each ['iphone', 'android', 'androidtv'] as const as g (g)}
            <button type="button" onclick={() => show(g)}>
              <DeviceIcon d={deviceIcons[g]} size={26} stroke={1.8} />{groupNames[g]}
            </button>
          {/each}
          {#each ['mac', 'windows', 'linux'] as const as g (g)}
            <button type="button" onclick={() => show(g)}>
              <DeviceIcon d={deviceIcons[g]} size={26} stroke={1.8} />Desktop: {groupNames[g]}
            </button>
          {/each}
        </div>
      </article>
    {/if}
  </section>

  <section class="others" aria-label="Other platforms">
    {#if known}
      <button
        type="button"
        class="btn btn-ghost toggle"
        aria-expanded={othersOpen}
        aria-controls="others"
        onclick={() => (othersOpen = !othersOpen)}
      >
        {othersOpen ? 'Hide other platforms' : 'Other platforms'}
        <svg
          class:flip={othersOpen}
          width="18"
          height="18"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2.2"
          stroke-linecap="round"
          stroke-linejoin="round"
          aria-hidden="true"
        >
          <path d="M6 9l6 6 6-6" />
        </svg>
      </button>
    {/if}
    {#if showOthers}
      <div id="others" class="ogrid">
        {#each others as c (c.id)}
          <div class="ocard">
            <div class="oh">
              <DeviceIcon d={deviceIcons[c.icon]} size={24} stroke={1.8} />
              <h3>{c.name}</h3>
            </div>
            <p class="mut small">{c.line}</p>
            <ul>
              {#each c.files as f (f.label)}
                <li>
                  <a href={f.href} rel={f.href.startsWith('http') ? 'noopener' : undefined}>
                    <span class="fl">
                      <span class="fn">{f.label}</span>
                      <code>{f.file}</code>
                    </span>
                    <svg
                      width="18"
                      height="18"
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
                  </a>
                </li>
              {/each}
            </ul>
            {#if onComputer && (c.id === 'iphone' || c.id === 'android')}
              <div class="qr">
                <QrCode
                  text="{site.origin}/download"
                  label="QR code that opens {site.origin.replace('https://', '')}/download on a phone"
                />
                <span class="small mut">
                  On a computer? Scan this with your phone to open this page there.
                </span>
              </div>
            {/if}
            <button type="button" class="linkbtn" onclick={() => show(c.id === 'desktop' ? 'mac' : c.id)}>
              Show the install steps
            </button>
          </div>
        {/each}
      </div>
    {/if}
  </section>

  <section class="after" aria-labelledby="after-h">
    <div>
      <h2 id="after-h">After you install</h2>
      <p class="mut">
        Every Yorin app updates itself. Add the sources you choose, sign in to your trackers, and, if you
        like, a Yorin account to set up your other devices.
      </p>
    </div>
    <div>
      <h3>Moving from another app?</h3>
      <p class="mut">Restore a Mihon or Aniyomi backup from Settings, or import your tracker lists.</p>
    </div>
    <div>
      <h3>Every release</h3>
      <p class="mut">Release notes and every file are on GitHub.</p>
      <ul class="rel">
        {#each releaseLinks as r (r.href)}
          <li><a href={r.href} rel="noopener">{r.label}</a></li>
        {/each}
      </ul>
      <p class="small"><a href="/changelog">Changelog on this site</a></p>
    </div>
  </section>
</div>

<style>
  .page {
    padding-top: 56px;
  }
  .mut {
    color: var(--color-mut);
  }
  .small {
    font-size: 15px;
  }
  .head {
    display: flex;
    flex-direction: column;
    gap: 28px;
    padding-bottom: 40px;
  }
  .row {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: end;
    gap: 16px;
  }
  .title {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  h1 {
    font-size: clamp(44px, 6vw, 80px);
    letter-spacing: -0.04em;
  }
  .detect {
    font-size: 19px;
    color: var(--color-mut);
  }
  .latest {
    font-size: 15px;
    color: var(--color-mut);
  }

  .big {
    background: var(--color-card-solid);
    border: 1px solid var(--color-line);
    border-radius: 32px;
    padding: clamp(24px, 4vw, 44px);
  }
  .main {
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
    gap: 40px;
  }
  .left,
  .right {
    display: flex;
    flex-direction: column;
    gap: 18px;
  }
  .who {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  .pic {
    display: grid;
    place-items: center;
    flex: none;
    width: 56px;
    height: 56px;
    border-radius: 16px;
    background: var(--color-bg-2);
  }
  .big h2 {
    font-size: clamp(32px, 3.6vw, 46px);
    letter-spacing: -0.025em;
  }
  .lead {
    max-width: 46ch;
  }
  .actions {
    display: flex;
    flex-direction: column;
    gap: 10px;
    max-width: 460px;
  }
  .action {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 14px;
    min-height: 68px;
    padding: 12px 22px;
    border-radius: 20px;
    box-shadow: inset 0 0 0 1.5px var(--color-line);
    transition: transform 0.32s cubic-bezier(0.3, 1.4, 0.5, 1);
  }
  .action.primary {
    background: var(--color-primary);
    color: var(--color-on-primary);
    box-shadow: none;
  }
  .action:hover {
    transform: translateY(-2px);
  }
  .al {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .at {
    font-weight: 650;
    font-size: 17px;
  }
  .af {
    font-size: 13px;
    opacity: 0.85;
    overflow-wrap: anywhere;
  }
  .help {
    padding: 14px 16px;
    border-radius: 16px;
    background: var(--color-bg-2);
    font-size: 15px;
    max-width: 460px;
  }
  .right h3 {
    font-size: 20px;
  }
  .steps {
    list-style: none;
    display: flex;
    flex-direction: column;
    gap: 16px;
  }
  .steps li {
    display: flex;
    gap: 14px;
  }
  .num {
    display: grid;
    place-items: center;
    flex: none;
    width: 32px;
    height: 32px;
    border-radius: 50%;
    border: 1.5px solid var(--color-line);
    font-weight: 650;
    font-size: 15px;
  }
  .st {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding-top: 3px;
  }
  code.block {
    display: block;
    padding: 10px 12px;
    border-radius: 10px;
    background: var(--color-bg-2);
    font-size: 14px;
  }
  .note {
    font-size: 15px;
    color: var(--color-mut);
    border-top: 1px solid var(--color-line);
    padding-top: 14px;
  }

  .unknown {
    display: flex;
    flex-direction: column;
    gap: 20px;
  }
  .unknown h2 {
    font-size: clamp(28px, 3.2vw, 40px);
  }
  .chooser {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
    gap: 12px;
  }
  .chooser button {
    min-height: 88px;
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 16px;
    border-radius: 20px;
    border: 1.5px solid var(--color-line);
    background: var(--color-bg-2);
    font-size: 17px;
    font-weight: 600;
    cursor: pointer;
    text-align: left;
  }
  .chooser button:hover {
    border-color: var(--color-text);
  }

  .others {
    padding-bottom: 72px;
  }
  .toggle {
    --btn-h: 52px;
  }
  .toggle svg {
    transition: transform var(--dur-base);
  }
  .toggle svg.flip {
    transform: rotate(180deg);
  }
  .ogrid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
    gap: 16px;
    margin-top: 20px;
  }
  .ocard {
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 22px;
    border-radius: 24px;
    border: 1px solid var(--color-line);
    background: var(--color-card-solid);
  }
  .oh {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  .oh h3 {
    font-size: 21px;
    letter-spacing: -0.025em;
  }
  .ocard ul {
    list-style: none;
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  .ocard li a {
    display: flex;
    justify-content: space-between;
    gap: 10px;
    align-items: center;
    min-height: 44px;
    padding: 8px 12px;
    border-radius: 12px;
    background: var(--color-bg-2);
  }
  .fl {
    display: flex;
    flex-direction: column;
  }
  .fn {
    font-weight: 600;
    font-size: 15px;
  }
  .fl code {
    padding: 0;
    background: none;
    font-size: 12.5px;
    color: var(--color-mut);
  }
  .qr {
    display: flex;
    gap: 14px;
    align-items: center;
  }
  .linkbtn {
    align-self: flex-start;
    min-height: 44px;
    padding: 0 4px;
    border: 0;
    background: transparent;
    font-size: 15px;
    font-weight: 600;
    text-decoration: underline;
    cursor: pointer;
  }

  .after {
    padding-block: 64px;
    background: var(--color-bg-2);
    /* Full-bleed band inside the centred container. */
    box-shadow: 0 0 0 100vmax var(--color-bg-2);
    clip-path: inset(0 -100vmax);
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
    gap: 32px;
  }
  .after > div {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .after h2 {
    font-size: 30px;
  }
  .after h3 {
    font-size: 20px;
  }
  .rel {
    list-style: none;
    display: grid;
    gap: 4px;
    font-weight: 600;
  }
  .rel a,
  .after .small a {
    text-decoration: underline;
    text-underline-offset: 3px;
  }

  @media (max-width: 900px) {
    .main {
      grid-template-columns: minmax(0, 1fr);
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .action,
    .toggle svg {
      transition: none;
    }
  }
</style>
