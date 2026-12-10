<script lang="ts">
  import { goto } from '$app/navigation';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconSquare from '$lib/ds/components/IconSquare.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import type { SourceRow } from './rows';

  /**
   * A source's own sheet (docs/sources-page.md): its health and the fix, Browse, Update and Share link, its settings,
   * where it came from, and Remove.
   */
  let {
    open = $bindable(false),
    row,
    onremove,
  }: { open?: boolean; row: SourceRow | null; onremove: (row: SourceRow) => void } = $props();

  async function share() {
    if (!row?.shareUrl) return;
    await navigator.clipboard?.writeText(row.shareUrl);
    ui.toast({ title: 'Link copied', detail: 'The address of the repo it came from.' });
  }
  async function fix() {
    await row?.fix?.();
  }
</script>

<Sheet bind:open label={row?.name ?? 'Source'} width={460}>
  {#if row}
    <div class="sheet">
      <div class="head">
        {#if row.glyph}
          <IconSquare icon={row.glyph.icon} color={row.glyph.color} size={56} />
        {:else}
          <SourceIcon src={row.iconUrl} name={row.name} local={row.local} size={56} />
        {/if}
        <div class="titles">
          <h2>{row.name}</h2>
          <p>{row.subtitle}</p>
        </div>
      </div>

      <div class="status {row.health.tone}" role="status">
        <span class="dot"></span>
        <div class="words">
          <strong>{row.health.label}</strong>
          {#if row.health.detail}<span>{row.health.detail}</span>{/if}
        </div>
        {#if row.health.actionLabel && row.fix}
          <Button size="sm" variant="secondary" onclick={() => void fix()}>{row.health.actionLabel}</Button>
        {/if}
      </div>

      <div class="buttons">
        {#if row.href}
          <Button variant="mode" full onclick={() => ((open = false), void goto(row.href!))}>Browse</Button>
        {/if}
        {#if row.update && row.health.action !== 'update'}
          <Button variant="secondary" full onclick={() => void row.update?.()}>Update</Button>
        {/if}
        {#if row.shareUrl}
          <Button variant="secondary" icon="share" aria-label="Share link" onclick={() => void share()} />
        {/if}
      </div>

      {#if row.settings}
        <h3>SOURCE SETTINGS</h3>
        <button type="button" class="line" onclick={() => ((open = false), row.settings?.())}>
          <span>Settings</span>
          <Icon name="forward" size={14} />
        </button>
      {/if}

      {#if row.about.length}
        <h3>ABOUT</h3>
        <div class="about">
          {#each row.about as line (line)}<p>{line}</p>{/each}
        </div>
      {/if}

      {#if row.item}
        <button type="button" class="remove" onclick={() => ((open = false), onremove(row))}>
          Remove source
        </button>
      {/if}
    </div>
  {/if}
</Sheet>

<style>
  .sheet {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .head {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  h2 {
    font-size: 20px;
    font-weight: 700;
  }
  .titles p {
    font-size: 13px;
    color: var(--color-text-2);
    margin-top: 2px;
  }
  .status {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 12px 12px 12px 14px;
    border-radius: 14px;
    background: color-mix(in srgb, var(--tone) 10%, transparent);
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--tone) 28%, transparent);
    --tone: var(--sys-green);
  }
  .status.warn {
    --tone: var(--sys-orange);
  }
  .status.bad {
    --tone: var(--sys-red);
  }
  .status.info {
    --tone: var(--mode-accent);
  }
  .dot {
    width: 9px;
    height: 9px;
    flex: none;
    border-radius: 50%;
    background: var(--tone);
  }
  .words {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    font-size: 14px;
  }
  .words span {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .buttons {
    display: flex;
    gap: 8px;
  }
  h3 {
    margin-top: 6px;
    font-size: 12px;
    font-weight: 600;
    letter-spacing: 0.06em;
    color: var(--color-text-3);
  }
  .line {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 13px 14px;
    border: none;
    border-radius: 16px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--color-text);
    font: inherit;
    font-size: 15px;
  }
  .about {
    padding: 12px 14px;
    border-radius: 16px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    font-size: 13px;
    color: var(--color-text-2);
    line-height: 1.7;
  }
  .remove {
    margin-top: 6px;
    padding: 13px 14px;
    border: none;
    border-radius: 16px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--sys-red);
    font: inherit;
    font-size: 15px;
    font-weight: 600;
  }
  .remove:hover {
    background: var(--color-hover);
  }
</style>
