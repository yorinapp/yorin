<script lang="ts">
  import Icon from './Icon.svelte';
  import {
    coverTitle,
    initials,
    isNovelKind,
    posterAccent,
    posterIcon,
    titleHue,
    usableSrc,
    type PosterKind,
  } from './poster';

  /**
   * Every cover, poster, still, backdrop and avatar in the app. A tinted gradient with the title's initials (or the
   * kind's icon) sits underneath; the real image fades in on top once it has decoded and simply disappears when it
   * fails (404, refused, empty URL), so there is never a broken-image icon or alt text.
   */
  let {
    src,
    title = '',
    kind = 'manga',
    ratio = '2 / 3',
    fit = 'cover',
    icon,
    rounded = true,
    bare = false,
    class: className = '',
    onfail,
    onloaded,
  }: {
    src: string | null | undefined;
    title?: string | null;
    kind?: PosterKind;
    ratio?: string | null;
    fit?: 'cover' | 'contain';
    /** Show the kind's icon instead of initials (stills, backdrops). */
    icon?: boolean;
    rounded?: boolean;
    /** No placeholder at all (hero backdrops): transparent until the image arrives. */
    bare?: boolean;
    class?: string;
    /** The image failed to load (404, refused): the caller may show another source. */
    onfail?: () => void;
    /** The image finished loading. */
    onloaded?: () => void;
  } = $props();

  let failed = $state<string | null>(null);
  let loaded = $state<string | null>(null);
  const live = $derived(usableSrc(src) && failed !== src ? src : null);
  const text = $derived(icon ? '' : initials(title));
  /** A novel without a cover gets a generated one: its title in the book serif on a calm gradient from the title. */
  const generated = $derived(!bare && !icon && isNovelKind(kind) && coverTitle(title) !== '');
  const hue = $derived(titleHue(title));
  const shown = $derived(live !== null && loaded === live);

  /** A cached image can finish before the listeners exist: check once on mount. */
  function settle(img: HTMLImageElement) {
    const s = img.getAttribute('src');
    if (img.complete) {
      if (img.naturalWidth > 0) {
        loaded = s;
        onloaded?.();
      } else if (s) {
        failed = s;
        onfail?.();
      }
    }
  }
</script>

<div
  class="poster {className}"
  class:rounded
  class:shown
  class:bare
  style:aspect-ratio={ratio ?? undefined}
  style:height={ratio ? undefined : '100%'}
  style:--ph={posterAccent[kind]}
  style:--hue={generated ? hue : undefined}
>
  {#if !bare}
    <div class="ph" class:gen={generated} aria-hidden="true">
      {#if generated}
        <span class="gt">{coverTitle(title)}</span>
      {:else if text}
        <span class="ini">{text}</span>
      {:else}
        <span class="ico"><Icon name={posterIcon[kind]} size={22} stroke={1.6} /></span>
      {/if}
    </div>
  {/if}
  {#if live}
    {#key live}
      <img
        src={live}
        alt=""
        loading="lazy"
        decoding="async"
        draggable="false"
        style:object-fit={fit}
        class:in={loaded === live}
        onload={() => {
          loaded = live;
          onloaded?.();
        }}
        onerror={() => {
          failed = live;
          onfail?.();
        }}
        use:settle
      />
    {/key}
  {/if}
</div>

<style>
  .poster {
    position: relative;
    width: 100%;
    overflow: hidden;
    isolation: isolate;
    container-type: inline-size;
    background: color-mix(in srgb, var(--ph) 22%, var(--color-fill, #222));
  }
  .bare {
    background: none;
  }
  .rounded {
    border-radius: var(--art-radius, var(--radius-md));
  }
  .ph {
    position: absolute;
    inset: 0;
    display: grid;
    place-items: center;
    color: rgb(255 255 255 / 0.92);
    background:
      radial-gradient(120% 80% at 20% 0%, color-mix(in srgb, var(--ph) 70%, white 12%) 0%, transparent 60%),
      radial-gradient(90% 70% at 100% 100%, color-mix(in srgb, var(--ph) 55%, black 45%) 0%, transparent 70%),
      linear-gradient(
        160deg,
        color-mix(in srgb, var(--ph) 82%, #1b1b2a),
        color-mix(in srgb, var(--ph) 38%, #0c0c14)
      );
    transition: opacity 0.4s var(--ease-out, ease);
  }
  .ph.gen {
    align-content: center;
    padding: 12cqw 10cqw;
    background:
      radial-gradient(110% 70% at 15% 0%, oklch(0.5 0.07 var(--hue) / 0.55) 0%, transparent 65%),
      linear-gradient(165deg, oklch(0.4 0.06 var(--hue)), oklch(0.24 0.045 calc(var(--hue) + 35)));
  }
  .gt {
    font-family: 'Newsreader', Georgia, 'Times New Roman', serif;
    font-weight: 500;
    font-size: clamp(11px, 11cqw, 26px);
    line-height: 1.18;
    text-align: center;
    text-wrap: balance;
    overflow-wrap: anywhere;
    display: -webkit-box;
    -webkit-line-clamp: 6;
    line-clamp: 6;
    -webkit-box-orient: vertical;
    overflow: hidden;
    text-shadow: 0 1px 10px rgb(0 0 0 / 0.25);
    user-select: none;
  }
  .shown .ph {
    opacity: 0;
  }
  .ini {
    font-weight: 800;
    font-size: clamp(11px, 24cqw, 56px);
    letter-spacing: -0.02em;
    line-height: 1;
    text-shadow: 0 1px 12px rgb(0 0 0 / 0.25);
    user-select: none;
  }
  .ico {
    display: grid;
    place-items: center;
    width: clamp(18px, 26cqw, 44px);
    height: clamp(18px, 26cqw, 44px);
    opacity: 0.85;
  }
  .ico :global(svg) {
    width: 100%;
    height: 100%;
  }
  img {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    display: block;
    opacity: 0;
    transition: opacity 0.35s var(--ease-out, ease);
  }
  img.in {
    opacity: 1;
  }
</style>
