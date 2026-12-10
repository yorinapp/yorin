<script lang="ts">
  import { fade } from 'svelte/transition';
  import { reducedMotion } from '$lib/ds/components/motion';
  import { formatCombo } from '$lib/keys/combo';
  import { keys } from '$lib/keys/scopes.svelte';
  import { isMac } from '$lib/platform';

  /** The reader's shortcuts (?), grouped. Esc, ? or any click closes it. */
  let { open = $bindable(false), pdf = false }: { open?: boolean; pdf?: boolean } = $props();

  type Group = { title: string; items: [string[], string][] };
  const pdfGroups: Group[] = [
    {
      title: 'Turning pages',
      items: [
        [['ArrowLeft', 'ArrowRight'], 'Previous / next page'],
        [['Space', 'Shift+Space'], 'Next / previous page'],
        [['ArrowUp', 'ArrowDown'], 'Scroll, then turn at the edge'],
        [['Home', 'End'], 'First / last page'],
      ],
    },
    {
      title: 'Zoom',
      items: [
        [['=', '-'], 'Zoom in / out'],
        [['0'], 'Fit page'],
        [['W'], 'Fit width'],
        [['F'], 'Full screen'],
      ],
    },
    {
      title: 'Panels',
      items: [
        [['T'], 'Outline and pages'],
        [['Mod+F'], 'Search in the PDF'],
        [['Mod+G', 'Shift+Mod+G'], 'Next / previous match'],
        [['A'], 'Display: theme, two pages, crop'],
        [['?'], 'This list'],
        [['Escape'], 'Close the top panel, then hide the controls'],
      ],
    },
  ];
  const bookGroups: { title: string; items: [string[], string][] }[] = [
    {
      title: 'Turning pages',
      items: [
        [['ArrowLeft', 'ArrowRight'], 'Previous / next page'],
        [['Space', 'Shift+Space'], 'Next / previous page'],
        [['[', ']'], 'Previous / next chapter'],
        [['Home', 'End'], 'Start / end of the chapter'],
      ],
    },
    {
      title: 'Panels',
      items: [
        [['T'], 'Contents, bookmarks and highlights'],
        [['Mod+F'], 'Search in the book'],
        [['A'], 'Reading settings'],
        [['?'], 'This list'],
        [['Escape'], 'Close the top panel, then hide the controls'],
      ],
    },
    {
      title: 'Reading',
      items: [
        [['B'], 'Bookmark this page'],
        [['R'], 'Read aloud'],
        [['F'], 'Full screen'],
        [['=', '-'], 'Larger / smaller text'],
        [['Mod+G', 'Shift+Mod+G'], 'Next / previous search match'],
      ],
    },
  ];

  $effect(() => {
    if (!open) return;
    return keys.push(
      'reader-help',
      [
        { combo: 'Escape', run: () => (open = false) },
        { combo: '?', run: () => (open = false) },
      ],
      { modal: true },
    );
  });
</script>

{#if open}
  <div
    class="scrim"
    role="presentation"
    onclick={() => (open = false)}
    transition:fade={{ duration: reducedMotion() ? 0 : 140 }}
  >
    <div class="card" role="dialog" aria-label="Keyboard shortcuts">
      <h2>Keyboard shortcuts</h2>
      <div class="cols">
        {#each pdf ? pdfGroups : bookGroups as g (g.title)}
          <section>
            <h3>{g.title}</h3>
            {#each g.items as [combos, label] (label)}
              <div class="row">
                <span class="keys">
                  {#each combos as c (c)}<kbd>{formatCombo(c, isMac)}</kbd>{/each}
                </span>
                <span class="label">{label}</span>
              </div>
            {/each}
          </section>
        {/each}
      </div>
    </div>
  </div>
{/if}

<style>
  .scrim {
    position: absolute;
    inset: 0;
    z-index: 12;
    display: grid;
    place-items: center;
    padding: 24px;
    background: rgb(0 0 0 / 0.5);
  }
  .card {
    width: min(780px, 100%);
    max-height: 100%;
    overflow: auto;
    padding: 22px 26px;
    border-radius: var(--radius-xl);
    background: var(--color-card);
    color: var(--color-text);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--shadow-3);
    font-family: var(--font-sans);
  }
  h2 {
    margin: 0 0 14px;
    font: 700 17px var(--font-sans);
  }
  .cols {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
    gap: 8px 28px;
  }
  h3 {
    margin: 8px 0 6px;
    color: var(--color-text-3);
    font: 700 11px var(--font-sans);
    letter-spacing: 0.08em;
    text-transform: uppercase;
  }
  .row {
    display: flex;
    flex-direction: column;
    gap: 3px;
    padding: 6px 0;
    font-size: 13px;
  }
  .keys {
    display: flex;
    gap: 4px;
  }
  kbd {
    min-width: 22px;
    padding: 2px 7px;
    border-radius: 6px;
    background: var(--color-fill);
    box-shadow: inset 0 -1px 0 var(--color-separator);
    color: var(--color-text-2);
    font: 600 12px var(--font-sans);
    text-align: center;
  }
  .label {
    color: var(--color-text);
  }
</style>
