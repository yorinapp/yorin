<script lang="ts">
  import { initials } from './format';
  import { account } from './store.svelte';

  /** A round picture (Google / Discord avatar), or the initials on the accent when there's none or it fails. */
  let {
    name,
    url,
    size = 36,
    gradient = false,
  }: { name: string; url: string | null | undefined; size?: number; gradient?: boolean } = $props();
  let failed = $state<string | null>(null);
  const src = $derived(account.img(url));
</script>

<span
  class="avatar"
  class:gradient
  style:width="{size}px"
  style:height="{size}px"
  style:font-size="{Math.round(size * 0.38)}px"
>
  {#if src && failed !== src}
    <img {src} alt="" referrerpolicy="no-referrer" onerror={() => (failed = src)} />
  {:else}
    <span aria-hidden="true">{initials(name || '?')}</span>
  {/if}
</span>

<style>
  .avatar {
    flex: none;
    display: inline-grid;
    place-items: center;
    border-radius: 50%;
    overflow: hidden;
    background: var(--color-primary-soft);
    color: var(--color-accent-text);
    font-weight: 700;
    letter-spacing: 0.02em;
    box-shadow: 0 0 0 0.5px var(--color-hairline);
  }
  .gradient {
    background: linear-gradient(
      135deg,
      var(--color-primary),
      color-mix(in srgb, var(--color-primary) 55%, var(--color-accent-text))
    );
    color: var(--color-on-primary);
  }
  img {
    width: 100%;
    height: 100%;
    object-fit: cover;
  }
</style>
