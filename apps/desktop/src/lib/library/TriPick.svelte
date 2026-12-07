<script lang="ts">
  /**
   * A tri-state filter as three small pills: Any · Include · Exclude (0, 1, 2, as the library's `Tri`). Arrow keys
   * move between them, like a segmented control.
   */
  let { value, label, onchange }: { value: 0 | 1 | 2; label: string; onchange: (v: 0 | 1 | 2) => void } =
    $props();

  const options = [
    { v: 0, text: 'Any' },
    { v: 1, text: 'Include' },
    { v: 2, text: 'Exclude' },
  ] as const;
  let buttons: HTMLButtonElement[] = $state([]);

  function key(e: KeyboardEvent) {
    const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    const next = ((value + d + 3) % 3) as 0 | 1 | 2;
    onchange(next);
    buttons[next]?.focus();
  }
</script>

<div class="tri" role="radiogroup" aria-label={label} tabindex="-1" onkeydown={key}>
  {#each options as o (o.v)}
    <button
      bind:this={buttons[o.v]}
      type="button"
      role="radio"
      aria-checked={value === o.v}
      tabindex={value === o.v ? 0 : -1}
      class:on={value === o.v}
      class:inc={o.v === 1}
      class:exc={o.v === 2}
      onclick={() => onchange(o.v)}
    >
      {o.text}
    </button>
  {/each}
</div>

<style>
  .tri {
    display: inline-flex;
    gap: 2px;
    padding: 2px;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    flex: none;
  }
  button {
    height: 26px;
    padding: 0 9px;
    border: none;
    border-radius: var(--radius-pill);
    background: transparent;
    color: var(--color-text-2);
    font-size: 11.5px;
    font-weight: 600;
    transition:
      background var(--dur-fast),
      color var(--dur-fast);
  }
  button:hover {
    color: var(--color-text);
  }
  button.on {
    background: var(--color-card);
    color: var(--color-text);
    box-shadow: 0 1px 2px rgb(0 0 0 / 0.12);
  }
  button.on.inc {
    background: var(--mode-accent, var(--color-primary));
    color: var(--mode-on, #fff);
  }
  button.on.exc {
    background: var(--color-danger);
    color: #fff;
  }
  button:focus-visible {
    outline: none;
    box-shadow: 0 0 0 2px var(--color-focus);
  }
</style>
