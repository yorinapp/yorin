<script lang="ts">
  /** The person's shared picture, loaded at runtime (never bundled); the initial in a circle while loading or on failure. */
  import { isTauri, platform } from '$lib/platform';
  import { remoteImg } from '$lib/account/format';
  let { name, src }: { name: string; src: string | null } = $props();
  // Through the app's image route (disk-cached): the CSP allows no remote image hosts.
  const url = $derived(remoteImg(src, isTauri, platform === 'windows'));
  let failed = $state(false);
</script>

<span class="av" aria-hidden="true">
  <span class="ini">{name.slice(0, 1).toUpperCase()}</span>
  {#if url && !failed}
    <img src={url} alt="" loading="lazy" referrerpolicy="no-referrer" onerror={() => (failed = true)} />
  {/if}
</span>

<style>
  .av {
    position: relative;
    flex: none;
    width: 40px;
    height: 40px;
    border-radius: 50%;
    overflow: hidden;
    display: grid;
    place-items: center;
    background: color-mix(in srgb, var(--color-accent) 18%, transparent);
    color: var(--color-accent);
    font-weight: 700;
    font-size: 16px;
  }
  img {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    object-fit: cover;
  }
</style>
