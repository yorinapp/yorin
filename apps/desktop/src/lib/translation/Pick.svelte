<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';

  /** A value with a chevron that opens a native menu: the trailing end of a settings row. */
  let {
    label,
    value,
    options,
    onchange,
  }: {
    label: string;
    value: string | number;
    options: { value: string | number; label: string }[];
    onchange: (v: string) => void;
  } = $props();
  const shown = $derived(options.find((o) => String(o.value) === String(value))?.label ?? '');
</script>

<span class="pick">
  <span class="val">{shown}</span>
  <Icon name="forward" size={15} stroke={2.2} />
  <select aria-label={label} value={String(value)} onchange={(e) => onchange(e.currentTarget.value)}>
    {#each options as o (o.value)}<option value={String(o.value)}>{o.label}</option>{/each}
  </select>
</span>

<style>
  .pick {
    position: relative;
    display: inline-flex;
    align-items: center;
    gap: 6px;
    color: var(--color-text-2);
    font-size: 14px;
  }
  select {
    position: absolute;
    inset: -8px -6px;
    width: calc(100% + 12px);
    opacity: 0;
    cursor: pointer;
    font: inherit;
  }
  .pick:focus-within {
    outline: 2px solid var(--color-focus);
    outline-offset: 4px;
    border-radius: 6px;
  }
</style>
