<script lang="ts">
  import { device, groupOf, type DeviceGroup } from '$lib/device.svelte.ts';
  import { deviceIcons } from '$lib/downloads.ts';
  import shotManifest from '$lib/shots.json';
  import {
    platformOf,
    resolveShot,
    screens,
    sections,
    type Screen,
    type Section,
    type ShowDevice,
  } from '$lib/showcase.ts';
  import PhoneFrame from './PhoneFrame.svelte';
  import Shot, { type ShotName } from './Shot.svelte';
  import WindowFrame from './WindowFrame.svelte';
  import DeviceIcon from './DeviceIcon.svelte';
  import TypeIcon, { type TypeName } from './TypeIcon.svelte';

  const have = new Set(Object.keys(shotManifest));

  const devices: { id: ShowDevice; label: string; icon: string; app: string }[] = [
    { id: 'iphone', label: 'iPhone', icon: deviceIcons.iphone, app: 'iPhone' },
    { id: 'android', label: 'Android', icon: deviceIcons.android, app: 'Android' },
    { id: 'tv', label: 'Android TV', icon: deviceIcons.androidtv, app: 'Android TV' },
    { id: 'desktop', label: 'Desktop', icon: deviceIcons.mac, app: 'Desktop' },
  ];
  const toShowDevice: Record<DeviceGroup, ShowDevice> = {
    iphone: 'iphone',
    android: 'android',
    androidtv: 'tv',
    mac: 'desktop',
    windows: 'desktop',
    linux: 'desktop',
  };
  const secIcon: Record<Section, TypeName> = {
    manga: 'manga',
    anime: 'anime',
    movies: 'movie',
    novels: 'novel',
  };
  const dotColor: Record<Section, string> = {
    manga: 'var(--mode-manga)',
    anime: 'var(--mode-anime)',
    movies: 'var(--mode-movies)',
    novels: 'var(--mode-novels)',
  };

  let section = $state<Section>('manga');
  let dev = $state<ShowDevice>('android');
  let screen = $state<Screen>('library');

  // The hero's constellation tiles pick a section here.
  $effect(() => {
    const on = (e: Event) => {
      const s = (e as CustomEvent<Section>).detail;
      if (sections.some((x) => x.id === s)) section = s;
    };
    window.addEventListener('yorin:section', on);
    return () => window.removeEventListener('yorin:section', on);
  });

  // Start on the visitor's own device, unless they already chose one.
  let touched = false;
  $effect(() => {
    const g = device.ready ? groupOf(device.key) : null;
    if (g && !touched) dev = toShowDevice[g];
  });

  const kind = $derived(section === 'manga' ? 'manga' : section === 'novels' ? 'text' : 'video');
  const browseLabel = $derived(
    section === 'manga' ? 'Browse' : section === 'novels' ? 'Explore' : 'Discover',
  );
  const readLabel = $derived(kind === 'video' ? 'Player' : 'Reader');
  const screenLabel = $derived<Record<Screen, string>>({
    library: 'Library',
    browse: browseLabel,
    title: 'Title page',
    read: readLabel,
  });

  const noNovelsOnTv = $derived(dev === 'tv' && section === 'novels');
  const found = $derived(noNovelsOnTv ? null : resolveShot(have, dev, section, screen));
  const meta = $derived(found ? shotManifest[found.name as ShotName] : null);
  const landscape = $derived(!!meta && meta.width > meta.height);
  const form = $derived(dev === 'tv' ? 'tv' : platformOf[dev] === 'desktop' ? 'desk' : 'phone');
  const devInfo = $derived(devices.find((d) => d.id === dev)!);

  const capScreen = $derived(
    {
      library:
        'Library: everything you follow, with Continue at the top and new chapters and episodes counted on each cover.',
      browse: {
        manga: 'Browse the sources you added, or search all of them at once.',
        anime: 'Discover trending and seasonal anime, with an airing schedule.',
        movies: 'Discover what is trending, then watch from the services and servers you added.',
        novels: 'Explore trending novels and public-domain classics from Project Gutenberg.',
      }[section],
      title: 'Title page: chapters or episodes, your progress, and your tracker, in one place.',
      read: {
        manga: 'Minimal reader: just the page, a slider and up to three buttons.',
        video: 'Player: skip intro, subtitles or dub, and the next episode plays by itself.',
        text: 'Reader: your font, size, spacing and paper. It picks up where you left off.',
      }[kind],
    }[screen] + (dev === 'tv' ? ' On Android TV, built for the remote: the focused item grows.' : ''),
  );
  const note = $derived(
    !found || found.exact
      ? ''
      : found.borrowed
        ? `Captures for ${devInfo.app} are on the way. Showing the ${found.borrowed === 'ios' ? 'iPhone' : found.borrowed === 'android' ? 'Android' : 'desktop'} app for now.`
        : 'This exact screen is still being captured. Showing the closest one we have.',
  );
</script>

<div class="showcase">
  <div class="pickers">
    <div class="group tabs" role="group" aria-label="Section">
      {#each sections as s (s.id)}
        <button type="button" class="seg" aria-pressed={section === s.id} onclick={() => (section = s.id)}>
          <span class="ico" style:color={dotColor[s.id]}>
            <TypeIcon name={secIcon[s.id]} size={18} />
          </span>{s.label}
        </button>
      {/each}
    </div>
    <div class="group" role="group" aria-label="Device">
      {#each devices as d (d.id)}
        <button
          type="button"
          class="seg"
          aria-pressed={dev === d.id}
          onclick={() => {
            touched = true;
            dev = d.id;
          }}
        >
          <DeviceIcon d={d.icon} size={17} />{d.label}
        </button>
      {/each}
    </div>
    <div class="group" role="group" aria-label="Screen">
      {#each screens as s (s)}
        <button type="button" class="seg" aria-pressed={screen === s} onclick={() => (screen = s)}>
          {screenLabel[s]}
        </button>
      {/each}
    </div>
  </div>

  <div class="stage" data-form={form} data-landscape={landscape}>
    {#if noNovelsOnTv}
      <p class="none">
        Books are on phones, tablets and computers. On Android TV, Yorin is for manga, anime, movies and TV.
      </p>
    {:else if found && meta}
      {#key found.name}
        {#if form === 'phone'}
          <div class="frame" class:wide={landscape}>
            <PhoneFrame {landscape}>
              <Shot eager name={found.name as ShotName} sizes={landscape ? '640px' : '300px'} />
            </PhoneFrame>
          </div>
        {:else if form === 'desk'}
          <div class="frame desk">
            <WindowFrame label="Yorin">
              <Shot eager name={found.name as ShotName} sizes="(min-width: 1040px) 980px, 92vw" />
            </WindowFrame>
          </div>
        {:else}
          <div class="frame tv">
            <div class="tvbody">
              <div class="tvscreen">
                <Shot eager name={found.name as ShotName} sizes="(min-width: 1040px) 880px, 92vw" />
              </div>
            </div>
            <div class="tvstand" aria-hidden="true"></div>
          </div>
        {/if}
      {/key}
    {/if}
  </div>
  <p class="cap" aria-live="polite">
    {noNovelsOnTv ? '' : capScreen}
    {#if note}<span class="note">{note}</span>{/if}
  </p>
</div>

<style>
  .showcase {
    display: flex;
    flex-direction: column;
    gap: 18px;
    width: 100%;
  }
  .pickers {
    display: flex;
    flex-direction: column;
    gap: 10px;
    align-items: center;
  }
  .group {
    display: flex;
    flex-wrap: wrap;
    justify-content: center;
    gap: 6px;
  }
  .ico {
    display: inline-flex;
  }
  .seg[aria-pressed='true'] .ico {
    color: inherit !important;
  }
  .tabs {
    padding: 6px;
    border-radius: var(--radius-pill);
    border: 1px solid var(--color-line);
  }
  .stage {
    display: grid;
    place-items: center;
    min-height: 320px;
    padding: 12px 0;
  }
  .frame {
    width: min(300px, 100%);
    animation: pop 0.4s var(--ease-out);
  }
  .frame.wide {
    width: min(640px, 100%);
  }
  .frame.desk {
    width: min(980px, 100%);
  }
  .frame.tv {
    width: min(880px, 100%);
  }
  .tvbody {
    padding: 10px;
    border-radius: 18px;
    background: linear-gradient(145deg, #3a3b52, #15162a 55%, #2b2c44);
    box-shadow:
      0 0 0 1px rgb(255 255 255 / 0.08) inset,
      0 30px 60px -20px rgb(0 0 0 / 0.55);
  }
  .tvscreen {
    aspect-ratio: 16 / 9;
    overflow: hidden;
    border-radius: 8px;
    background: #000;
  }
  .tvscreen :global(img) {
    width: 100%;
    height: 100%;
    object-fit: cover;
    object-position: top;
  }
  .tvstand {
    width: 22%;
    height: 14px;
    margin: 0 auto;
    border-radius: 0 0 10px 10px;
    background: linear-gradient(#2b2c44, #15162a);
  }
  .none {
    max-width: 44ch;
    padding: 40px 24px;
    text-align: center;
    color: var(--color-mut);
    border: 1px dashed var(--color-line);
    border-radius: var(--radius-xl);
  }
  .cap {
    max-width: 64ch;
    margin: 0 auto;
    text-align: center;
    font-size: 15px;
    color: var(--color-mut);
  }
  .note {
    display: block;
    margin-top: 6px;
    font-size: 13px;
    font-style: italic;
  }
  @keyframes pop {
    from {
      opacity: 0;
      transform: translateY(8px) scale(0.99);
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .frame {
      animation: none;
    }
  }
</style>
