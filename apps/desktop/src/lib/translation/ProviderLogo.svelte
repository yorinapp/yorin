<script lang="ts">
  import { PROVIDER_LOGOS } from './logos';

  /** A provider's tile: its logo as a single-colour glyph, or the first letter where Simple Icons has none. */
  let { id, name, size = 30 }: { id: string; name: string; size?: number } = $props();
  const logo = $derived(PROVIDER_LOGOS[id]);
</script>

<span class="tile" style:width="{size}px" style:height="{size}px" aria-hidden="true">
  {#if logo}
    <svg viewBox="0 0 24 24" width={size * 0.6} height={size * 0.6} fill={logo.color ?? 'currentColor'}>
      <path d={logo.path} />
    </svg>
  {:else}
    <span class="letter" style:font-size="{size * 0.47}px">{name.slice(0, 1)}</span>
  {/if}
</span>

<style>
  .tile {
    display: inline-grid;
    place-items: center;
    flex: none;
    border-radius: 8px;
    background: var(--color-fill-2);
    color: var(--color-text);
  }
  .letter {
    font-weight: 700;
  }
</style>
