<script lang="ts">
  import { tick } from 'svelte';
  import Icon from '$lib/ds/components/Icon.svelte';

  /**
   * A filter capsule with its popover list (See all's Year and Genre): arrows move, Enter chooses, Esc closes, and
   * `filterable` adds a field that narrows the list. With a value it shows "Name: value" and a remove button.
   */
  let {
    name,
    value,
    options,
    filterable,
    onpick,
  }: {
    name: string;
    /** The chosen option's id, or null for Any. */
    value: string | null;
    options: { id: string; label: string }[];
    /** The filter field's placeholder; no field without it. */
    filterable?: string;
    onpick: (id: string | null) => void;
  } = $props();

  const uid = $props.id();
  let open = $state(false);
  let query = $state('');
  let active = $state(0);
  let root = $state<HTMLElement>();
  let trigger = $state<HTMLButtonElement>();
  let field = $state<HTMLInputElement>();
  let list = $state<HTMLDivElement>();

  const chosen = $derived(options.find((o) => o.id === value)?.label ?? null);
  const shown = $derived.by(() => {
    const q = query.trim().toLowerCase();
    const found = options.filter((o) => o.label.toLowerCase().includes(q));
    return q ? found : [{ id: '', label: 'Any' }, ...found];
  });

  async function show() {
    query = '';
    open = true;
    active = Math.max(
      0,
      shown.findIndex((o) => o.id === (value ?? '')),
    );
    await tick();
    (field ?? list)?.focus();
    reveal();
  }

  function close(refocus = true) {
    open = false;
    if (refocus) trigger?.focus();
  }

  function pick(id: string) {
    close();
    onpick(id || null);
  }

  function reveal() {
    list?.children[active]?.scrollIntoView({ block: 'nearest' });
  }

  function key(e: KeyboardEvent) {
    if (e.key === 'Escape') close();
    else if (e.key === 'ArrowDown') active = Math.min(shown.length - 1, active + 1);
    else if (e.key === 'ArrowUp') active = Math.max(0, active - 1);
    else if (e.key === 'Enter') {
      const o = shown[active];
      if (o) pick(o.id);
    } else return;
    e.preventDefault();
    e.stopPropagation();
    reveal();
  }
</script>

<svelte:window
  onpointerdown={(e) => {
    if (open && !root?.contains(e.target as Node)) close(false);
  }}
/>

<div class="menu" bind:this={root}>
  <span class="capsule" class:set={chosen !== null}>
    <button
      bind:this={trigger}
      type="button"
      class="main"
      aria-haspopup="listbox"
      aria-expanded={open}
      onclick={() => (open ? close() : void show())}
    >
      {chosen === null ? name : `${name}: ${chosen}`}
      <Icon name="chevron-down" size={14} stroke={2.2} />
    </button>
    {#if chosen !== null}
      <button type="button" class="remove" aria-label="Remove {chosen}" onclick={() => onpick(null)}>
        <Icon name="close" size={12} stroke={2.6} />
      </button>
    {/if}
  </span>

  {#if open}
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <div class="pop" onkeydown={key}>
      {#if filterable}
        <label class="field">
          <Icon name="search" size={14} />
          <input
            bind:this={field}
            bind:value={query}
            oninput={() => (active = 0)}
            placeholder={filterable}
            aria-label={filterable}
            aria-controls="{uid}-list"
            aria-activedescendant="{uid}-{active}"
          />
        </label>
      {/if}
      <div
        class="list"
        id="{uid}-list"
        role="listbox"
        aria-label={name}
        aria-activedescendant="{uid}-{active}"
        tabindex="-1"
        bind:this={list}
      >
        {#each shown as o, i (o.id)}
          <!-- svelte-ignore a11y_click_events_have_key_events -->
          <div
            id="{uid}-{i}"
            role="option"
            tabindex="-1"
            aria-selected={o.id === (value ?? '')}
            class:active={i === active}
            onpointermove={() => (active = i)}
            onclick={() => pick(o.id)}
          >
            <span class="tick">
              {#if o.id === (value ?? '')}<Icon name="check" size={14} stroke={2.4} />{/if}
            </span>
            {o.label}
          </div>
        {/each}
      </div>
      <p class="hint">↑↓ move · Enter choose · Esc close</p>
    </div>
  {/if}
</div>

<style>
  .menu {
    position: relative;
  }
  .capsule {
    display: inline-flex;
    align-items: center;
    border-radius: 999px;
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-separator);
  }
  .capsule.set {
    background: var(--color-primary-soft);
    box-shadow: inset 0 0 0 1px var(--color-primary);
  }
  button {
    border: none;
    background: transparent;
    color: var(--color-text);
    cursor: pointer;
  }
  .main {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    height: 34px;
    padding: 0 14px;
    border-radius: 999px;
    font-size: 13px;
    font-weight: 600;
  }
  .set .main {
    padding-right: 6px;
  }
  .remove {
    display: grid;
    place-items: center;
    width: 26px;
    height: 26px;
    margin-right: 4px;
    border-radius: 50%;
  }
  .remove:hover {
    background: var(--color-fill-2);
  }
  button:focus-visible,
  .capsule:has([aria-expanded='true']) {
    outline: 2px solid var(--color-primary);
    outline-offset: 1px;
  }
  .pop {
    position: absolute;
    z-index: 30;
    top: calc(100% + 8px);
    left: 0;
    width: 260px;
    padding: 8px;
    border-radius: var(--radius-lg);
    background: var(--color-elevated);
    box-shadow:
      var(--shadow-3),
      0 0 0 1px var(--color-separator);
  }
  .field {
    display: flex;
    align-items: center;
    gap: 6px;
    height: 32px;
    margin-bottom: 6px;
    padding: 0 10px;
    border-radius: 8px;
    background: var(--color-fill);
    color: var(--color-text-2);
  }
  .field:focus-within {
    box-shadow: 0 0 0 2px var(--color-focus);
  }
  input {
    flex: 1;
    min-width: 0;
    border: none;
    outline: none;
    background: transparent;
    color: var(--color-text);
    font: inherit;
    font-size: 13px;
  }
  .list {
    max-height: min(374px, 50vh);
    overflow-y: auto;
    outline: none;
  }
  [role='option'] {
    display: flex;
    align-items: center;
    gap: 8px;
    height: 34px;
    padding: 0 10px;
    border-radius: 8px;
    font-size: 14px;
    cursor: pointer;
  }
  [role='option'].active {
    background: var(--color-primary);
    color: var(--color-on-primary);
  }
  .tick {
    display: inline-flex;
    width: 16px;
  }
  .hint {
    margin: 6px 0 0;
    padding: 8px 10px 2px;
    border-top: 1px solid var(--color-separator);
    font-size: 12px;
    color: var(--color-text-2);
  }
</style>
