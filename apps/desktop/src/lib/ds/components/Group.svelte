<script lang="ts">
  import type { Snippet } from 'svelte';
  /** An inset grouped section, as iOS Settings: an uppercase header, rows in a card, an optional footer. */
  let { header, footer, children }: { header?: string; footer?: string; children: Snippet } = $props();
</script>

<section class="group">
  {#if header}<h3>{header}</h3>{/if}
  <div class="rows">{@render children()}</div>
  {#if footer}<p class="foot">{footer}</p>{/if}
</section>

<style>
  .group {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  h3 {
    margin: 0;
    padding-left: 4px;
    font-size: 15px;
    font-weight: 700;
    color: var(--color-text-2);
  }
  .rows {
    background: var(--color-card);
    border-radius: var(--radius-lg);
    overflow: hidden;
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .foot {
    padding: 0 4px;
    font-size: 12px;
    color: var(--color-text-2);
  }
</style>
