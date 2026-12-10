<script lang="ts">
  import { afterNavigate } from '$app/navigation';
  import { page } from '$app/state';
  import CrescentO from '$lib/brand/CrescentO.svelte';
  import Wordmark from '$lib/brand/Wordmark.svelte';
  import { device, groupOf } from '$lib/device.svelte.ts';
  import { deviceCard, deviceIcons, otherCards, type DownloadData } from '$lib/downloads.ts';
  import { nav, site } from '$lib/site.ts';
  import DeviceIcon from './DeviceIcon.svelte';
  import Icon from './Icon.svelte';
  import ThemeToggle from './ThemeToggle.svelte';

  let { downloads }: { downloads: DownloadData } = $props();

  let scrolled = $state(false);
  $effect(() => {
    const onScroll = () => (scrolled = window.scrollY > 8);
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => window.removeEventListener('scroll', onScroll);
  });

  const isCurrent = (href: string) => !href.includes('#') && page.url.pathname === href;

  let open = $state(false);
  let others = $state(false);
  let trigger = $state<HTMLButtonElement>();
  let pop = $state<HTMLDivElement>();

  const key = $derived(device.key);
  const known = $derived(key !== 'unknown');
  const card = $derived(known && key !== 'unknown' ? deviceCard(key, downloads) : null);
  const group = $derived(groupOf(key));
  const list = $derived(otherCards(known ? group : null, downloads));
  const showOthers = $derived(!known || others);

  function close(returnFocus = true) {
    open = false;
    if (returnFocus) trigger?.focus();
  }
  function toggle() {
    open = !open;
    if (open) others = false;
  }
  // Move focus into the popover when it opens.
  $effect(() => {
    if (open) pop?.querySelector<HTMLElement>('a, button')?.focus();
  });
  afterNavigate(() => (open = false));
  function onKeydown(e: KeyboardEvent) {
    if (open && e.key === 'Escape') {
      e.stopPropagation();
      close();
    }
  }
  function onDocClick(e: MouseEvent) {
    if (!open) return;
    const t = e.target as Node;
    if (!pop?.contains(t) && !trigger?.contains(t)) open = false;
  }
</script>

<svelte:window onkeydown={onKeydown} onclick={onDocClick} />

<a class="skip" href="#main">Skip to content</a>
<header class:scrolled>
  <div class="container bar">
    <a class="brand" href="/" aria-label="Yorin home">
      <CrescentO size={32} label="" />
      <span class="wm"><Wordmark height={19} label="Yorin" /></span>
    </a>
    <nav aria-label="Main" class="hnav">
      <ul>
        {#each nav as item (item.href)}
          <li>
            <a href={item.href} aria-current={isCurrent(item.href) ? 'page' : undefined}>{item.label}</a>
          </li>
        {/each}
      </ul>
    </nav>
    <div class="actions">
      <ThemeToggle />
      <a class="dc" href={site.discord} rel="noopener" aria-label="Yorin on Discord (opens Discord)">
        <Icon name="discord" size={19} />
        <span class="dc-t">Discord</span>
      </a>
      <div class="dl">
        <button
          bind:this={trigger}
          class="btn btn-primary dl-btn"
          type="button"
          aria-expanded={open}
          aria-controls="dl-pop"
          onclick={toggle}
        >
          <svg
            width="18"
            height="18"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="2.4"
            stroke-linecap="round"
            stroke-linejoin="round"
            aria-hidden="true"
          >
            <path d="M12 4v11M7 10l5 5 5-5M5 20h14" />
          </svg>
          Download
        </button>
        {#if open}
          <div bind:this={pop} id="dl-pop" class="pop" role="dialog" aria-label="Download Yorin">
            {#if card}
              <div class="who">
                <span class="ic"><DeviceIcon d={deviceIcons[card.group]} /></span>
                <div>
                  <div class="kick">{card.kicker}</div>
                  <div class="ttl">{card.title}</div>
                </div>
              </div>
              {#each card.actions.filter((a) => a.primary) as a (a.label)}
                <a
                  class="choice"
                  href={a.href}
                  rel={a.external || a.href.startsWith('http') ? 'noopener' : undefined}
                >
                  <span>
                    <span class="cl">{a.label}</span>
                    <span class="cf">{a.file}</span>
                  </span>
                  <svg
                    width="20"
                    height="20"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    stroke-width="2.4"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                    aria-hidden="true"
                  >
                    <path d="M12 4v11M7 10l5 5 5-5M5 20h14" />
                  </svg>
                </a>
              {/each}
              <p class="note">{card.popNote}</p>
              {#each card.extras as x (x.label)}
                <a class="extra" href={x.href}>{x.label}</a>
              {/each}
            {:else}
              <div class="who">
                <div>
                  <div class="ttl">Which device is it for?</div>
                  <p class="note">We couldn't tell what you're using. Pick one below.</p>
                </div>
              </div>
            {/if}
            <div class="more">
              {#if known}
                <button
                  type="button"
                  class="more-btn"
                  aria-expanded={others}
                  aria-controls="dl-others"
                  onclick={() => (others = !others)}
                >
                  Other platforms
                  <svg
                    class:flip={others}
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
                <ul id="dl-others">
                  {#each list as c (c.id)}
                    {@const first = c.files[0]}
                    <li>
                      <a
                        href={c.id === 'desktop'
                          ? '/download'
                          : c.id === 'iphone' || c.id === 'android' || c.id === 'androidtv'
                            ? `/download#${c.id}`
                            : (first?.href ?? '/download')}
                      >
                        <DeviceIcon d={deviceIcons[c.icon]} size={18} />
                        <span class="ol">
                          <span class="on">{c.name}</span>
                          <span class="of">{c.file}</span>
                        </span>
                      </a>
                    </li>
                  {/each}
                </ul>
              {/if}
            </div>
            <a class="extra" href="/download">All downloads and install help</a>
          </div>
        {/if}
      </div>
    </div>
  </div>
</header>

<style>
  .skip {
    position: absolute;
    left: 12px;
    top: -60px;
    z-index: 100;
    padding: 10px 14px;
    border-radius: var(--radius-md);
    background: var(--color-primary);
    color: var(--color-on-primary);
    font-weight: 600;
  }
  .skip:focus {
    top: 12px;
  }
  header {
    position: sticky;
    top: 0;
    z-index: 50;
    min-height: var(--header-h);
    border-bottom: 1px solid transparent;
    transition:
      background-color var(--dur-slow) var(--ease-out),
      border-color var(--dur-slow) var(--ease-out);
  }
  header.scrolled {
    background: color-mix(in srgb, var(--color-bg) 88%, transparent);
    border-bottom-color: var(--color-line);
    -webkit-backdrop-filter: blur(14px);
    backdrop-filter: blur(14px);
  }
  .bar {
    min-height: var(--header-h);
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px 20px;
  }
  .brand {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 6px 0;
    flex: none;
    color: var(--color-text);
    border-radius: var(--radius-sm);
  }
  .wm {
    padding-top: 3px;
  }
  .hnav {
    flex: 1;
  }
  .hnav ul {
    display: flex;
    gap: 22px;
    list-style: none;
  }
  .hnav a {
    display: block;
    padding: 10px 4px;
    font-size: 16px;
    font-weight: 500;
    color: var(--color-mut);
    transition: color var(--dur-base);
  }
  .hnav a:hover,
  .hnav a[aria-current='page'] {
    color: var(--color-text);
  }
  .actions {
    display: flex;
    align-items: center;
    gap: 8px;
    margin-left: auto;
  }
  .dc {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 8px;
    height: 44px;
    min-width: 44px;
    padding: 0 14px;
    border-radius: var(--radius-pill);
    border: 1px solid var(--color-line);
    font-size: 15px;
    font-weight: 600;
    color: var(--color-text);
    transition: background-color var(--dur-base);
  }
  .dc:hover {
    background: var(--color-fill-2);
  }
  @media (max-width: 640px) {
    .dc {
      padding: 0;
      width: 44px;
    }
    .dc-t {
      display: none;
    }
  }
  .dl {
    position: relative;
  }
  .dl-btn {
    --btn-h: 44px;
    padding: 0 20px;
  }
  .pop {
    position: absolute;
    right: 0;
    top: 56px;
    z-index: 61;
    width: min(400px, calc(100vw - 32px));
    display: flex;
    flex-direction: column;
    gap: 14px;
    padding: 20px;
    text-align: left;
    background: var(--color-card-solid);
    color: var(--color-text);
    border: 1px solid var(--color-line);
    border-radius: 24px;
    box-shadow: 0 24px 48px -12px rgb(0 0 0 / 0.45);
  }
  .who {
    display: flex;
    gap: 12px;
    align-items: center;
  }
  .ic {
    display: grid;
    place-items: center;
    flex: none;
    width: 44px;
    height: 44px;
    border-radius: 14px;
    background: var(--color-bg-2);
  }
  .kick {
    font-size: 13px;
    color: var(--color-mut);
  }
  .ttl {
    font-size: 19px;
    font-weight: 650;
    letter-spacing: -0.01em;
  }
  .choice {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    min-height: 56px;
    padding: 10px 18px;
    border-radius: 16px;
    background: var(--color-primary);
    color: var(--color-on-primary);
  }
  .cl {
    display: block;
    font-weight: 650;
    font-size: 16px;
  }
  .cf {
    display: block;
    font-size: 13px;
    overflow-wrap: anywhere;
  }
  .note {
    font-size: 14px;
    color: var(--color-mut);
  }
  .extra {
    font-size: 15px;
    font-weight: 500;
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  .more {
    border-top: 1px solid var(--color-line);
    padding-top: 6px;
  }
  .more-btn {
    display: flex;
    justify-content: space-between;
    align-items: center;
    width: 100%;
    min-height: 44px;
    padding: 0;
    border: 0;
    background: transparent;
    font-size: 15px;
    font-weight: 600;
    cursor: pointer;
  }
  .more-btn svg {
    transition: transform var(--dur-base);
  }
  .more-btn svg.flip {
    transform: rotate(180deg);
  }
  .more ul {
    display: flex;
    flex-direction: column;
    list-style: none;
  }
  .more li a {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 48px;
  }
  .ol {
    display: block;
  }
  .on {
    display: block;
    font-size: 15px;
    font-weight: 600;
  }
  .of {
    display: block;
    font-size: 13px;
    color: var(--color-mut);
    overflow-wrap: anywhere;
  }
  @media (max-width: 760px) {
    .hnav {
      order: 9;
      flex-basis: 100%;
    }
    .hnav ul {
      justify-content: center;
      padding-bottom: 8px;
    }
  }
  @media (prefers-reduced-motion: reduce) {
    header,
    .more-btn svg {
      transition: none;
    }
  }
</style>
