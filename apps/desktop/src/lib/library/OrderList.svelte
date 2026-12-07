<script lang="ts" generics="T extends string">
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { moved, type LayoutItem } from '$lib/settings/layout';

  /**
   * A list to reorder and switch on or off: drag a row by its handle, or use the up/down buttons (and ⌥↑ / ⌥↓ on a
   * focused row). `pinned` rows keep their place; `notes` add a line under a row.
   */
  let {
    items,
    labels,
    label,
    pinned = [],
    notes = {},
    onchange,
  }: {
    items: LayoutItem<T>[];
    labels: Record<T, string>;
    label: string;
    pinned?: T[];
    notes?: Partial<Record<T, string>>;
    onchange: (items: LayoutItem<T>[]) => void;
  } = $props();

  let dragging = $state<number | null>(null);
  let over = $state<number | null>(null);
  let rows: HTMLElement[] = $state([]);

  const fixed = (i: number) => pinned.includes(items[i]!.id);
  /** The nearest index a row can move to (pinned rows keep theirs). */
  function canMove(from: number, to: number) {
    return to >= 0 && to < items.length && !fixed(from) && !fixed(to);
  }
  function move(from: number, to: number, focus = false) {
    if (!canMove(from, to)) return;
    onchange(moved(items, from, to));
    if (focus) queueMicrotask(() => rows[to]?.querySelector<HTMLElement>('.handle')?.focus());
  }
  function key(e: KeyboardEvent, i: number) {
    if (!e.altKey) return;
    if (e.key === 'ArrowUp') {
      e.preventDefault();
      move(i, i - 1, true);
    } else if (e.key === 'ArrowDown') {
      e.preventDefault();
      move(i, i + 1, true);
    }
  }
</script>

<ul class="order" aria-label={label}>
  {#each items as item, i (item.id)}
    {@const pin = pinned.includes(item.id)}
    <li
      bind:this={rows[i]}
      class:off={!item.on}
      class:drag={dragging === i}
      class:over={over === i && dragging !== null && dragging !== i}
      draggable={!pin}
      ondragstart={(e) => {
        dragging = i;
        e.dataTransfer?.setData('text/plain', item.id);
        if (e.dataTransfer) e.dataTransfer.effectAllowed = 'move';
      }}
      ondragover={(e) => {
        if (dragging === null || !canMove(dragging, i)) return;
        e.preventDefault();
        over = i;
      }}
      ondragleave={() => over === i && (over = null)}
      ondrop={(e) => {
        e.preventDefault();
        if (dragging !== null) move(dragging, i);
        dragging = over = null;
      }}
      ondragend={() => (dragging = over = null)}
    >
      <span
        class="handle"
        class:pin
        tabindex={pin ? -1 : 0}
        role="button"
        aria-label={pin
          ? `${labels[item.id]} stays in place`
          : `Move ${labels[item.id]} (Alt+Up or Alt+Down)`}
        aria-disabled={pin}
        onkeydown={(e) => key(e, i)}
      >
        <Icon name={pin ? 'lock' : 'grip'} size={15} stroke={2} />
      </span>
      <span class="text">
        <span class="lbl">{labels[item.id]}</span>
        {#if notes[item.id]}<span class="note">{notes[item.id]}</span>{/if}
      </span>
      {#if !pin}
        <span class="moves">
          <IconButton
            icon="arrow-up"
            size="sm"
            label="Move {labels[item.id]} up"
            disabled={!canMove(i, i - 1)}
            onclick={() => move(i, i - 1)}
          />
          <IconButton
            icon="arrow-down"
            size="sm"
            label="Move {labels[item.id]} down"
            disabled={!canMove(i, i + 1)}
            onclick={() => move(i, i + 1)}
          />
        </span>
      {/if}
      <Toggle
        label="Show {labels[item.id]}"
        checked={item.on}
        onchange={(v) => onchange(items.map((x) => (x.id === item.id ? { ...x, on: v } : x)))}
      />
    </li>
  {/each}
</ul>

<style>
  .order {
    list-style: none;
    margin: 0;
    padding: 0;
  }
  li {
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 50px;
    padding: 6px 14px 6px 8px;
    border-top: 0.5px solid var(--color-separator);
    background: var(--color-card);
    transition:
      background var(--dur-fast),
      opacity var(--dur-fast),
      transform var(--dur-lift) var(--ease-lift);
  }
  li:first-child {
    border-top: none;
  }
  li.drag {
    opacity: 0.5;
  }
  li.over {
    background: color-mix(in srgb, var(--mode-accent, var(--color-primary)) 12%, var(--color-card));
    box-shadow: inset 0 2px 0 var(--mode-accent, var(--color-primary));
  }
  .handle {
    display: grid;
    place-items: center;
    width: 28px;
    height: 28px;
    flex: none;
    border-radius: 8px;
    color: var(--color-text-3);
    cursor: grab;
  }
  .handle.pin {
    cursor: default;
  }
  .handle:focus-visible {
    outline: none;
    box-shadow: 0 0 0 2px var(--color-focus);
  }
  .text {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .lbl {
    font-size: 14px;
    font-weight: 600;
  }
  .off .lbl {
    color: var(--color-text-2);
  }
  .note {
    font-size: 12px;
    color: var(--color-text-3);
  }
  .moves {
    display: flex;
    gap: 2px;
  }
</style>
