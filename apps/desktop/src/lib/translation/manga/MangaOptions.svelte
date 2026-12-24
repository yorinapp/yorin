<script lang="ts">
  import Group from '$lib/ds/components/Group.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import OcrModels from '../OcrModels.svelte';
  import Pick from '../Pick.svelte';
  import { translation } from '../store.svelte';
  import LetteringPreview from './LetteringPreview.svelte';
  import { FONTS, loadStyle, saveStyle, type LetterStyle } from './style';

  /** Settings › Translation › Manga & comics (`tr2-d-settings`): the live preview, then lettering and reading options. */
  let style = $state<LetterStyle>(loadStyle());
  const s = $derived(translation.settings!);
  const set = (patch: Partial<LetterStyle>) => (style = saveStyle(patch));
  const fontId = $derived(FONTS.some((f) => f.id === s.mangaFont) ? s.mangaFont : '');
</script>

<div class="stack">
  <LetteringPreview {style} />

  <Group header="Lettering">
    <div class="tiles" role="radiogroup" aria-label="Font">
      {#each FONTS as f (f.id)}
        <button
          type="button"
          class="tile"
          class:on={fontId === f.id}
          role="radio"
          aria-checked={fontId === f.id}
          onclick={() => void translation.save({ mangaFont: f.id })}
        >
          <span
            class="aa"
            style:font-family={f.stack}
            style:font-weight={f.id === 'clean' || f.id === 'serif' ? 800 : 700}
          >
            Aa
          </span>
          <span class="nm">{f.name}</span>
        </button>
      {/each}
    </div>
  </Group>

  <Group>
    <ListRow title="Size">
      {#snippet trailing()}
        <Pick
          label="Size"
          value={style.fixed}
          options={[
            { value: 0, label: 'Like the original' },
            { value: 14, label: 'Small' },
            { value: 18, label: 'Medium' },
            { value: 24, label: 'Large' },
          ]}
          onchange={(v) => set({ fixed: +v as LetterStyle['fixed'] })}
        />
      {/snippet}
    </ListRow>
    <ListRow title="Capitals">
      {#snippet trailing()}
        <Pick
          label="Capitals"
          value={s.mangaTextCase}
          options={[
            { value: 'auto', label: 'Like the original' },
            { value: 'upper', label: 'Always' },
            { value: 'normal', label: 'Never' },
          ]}
          onchange={(v) => void translation.save({ mangaTextCase: v })}
        />
      {/snippet}
    </ListRow>
    <ListRow title="Colours" subtitle="Text, outline and balloon from the page">
      {#snippet trailing()}
        <Pick
          label="Colours"
          value={style.colors}
          options={[
            { value: 'page', label: 'Match the page' },
            { value: 'plain', label: 'Black and white' },
          ]}
          onchange={(v) => set({ colors: v as LetterStyle['colors'] })}
        />
      {/snippet}
    </ListRow>
  </Group>

  <Group header="Reading">
    <ListRow
      title="Accuracy"
      subtitle="Faster uses the app's own models for Latin text; Best reads every language"
    >
      {#snippet trailing()}
        <Segmented
          size="sm"
          label="Accuracy"
          options={[
            { value: 'accurate', label: 'Best' },
            { value: 'fast', label: 'Faster' },
          ]}
          value={s.mangaOcr}
          onchange={(v) => void translation.save({ mangaOcr: v })}
        />
      {/snippet}
    </ListRow>
    <ListRow title="Skip text it isn't sure about" subtitle="Turn off to letter sound effects too">
      {#snippet trailing()}
        <Toggle
          label="Skip text it isn't sure about"
          checked={s.mangaMinConfidence > 0}
          onchange={(v) => void translation.save({ mangaMinConfidence: v ? 0.5 : 0 })}
        />
      {/snippet}
    </ListRow>
    <ListRow title="Blur pages until translated">
      {#snippet trailing()}
        <Toggle label="Blur pages until translated" checked={style.blur} onchange={(v) => set({ blur: v })} />
      {/snippet}
    </ListRow>
    <ListRow title="Pages ahead" subtitle="Translated before you get to them">
      {#snippet trailing()}
        <Pick
          label="Pages ahead"
          value={s.mangaAhead}
          options={[0, 1, 2, 3, 4, 5].map((n) => ({ value: n, label: String(n) }))}
          onchange={(v) => void translation.save({ mangaAhead: +v })}
        />
      {/snippet}
    </ListRow>
    <ListRow title="Show the original first">
      {#snippet trailing()}
        <Toggle
          label="Show the original first"
          checked={s.mangaShowOriginal}
          onchange={(v) => void translation.save({ mangaShowOriginal: v })}
        />
      {/snippet}
    </ListRow>
  </Group>

  <OcrModels />
</div>

<style>
  .stack {
    display: flex;
    flex-direction: column;
    gap: 22px;
  }
  .tiles {
    display: grid;
    grid-template-columns: repeat(4, 1fr);
    gap: 8px;
    padding: 10px;
  }
  .tile {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 4px;
    padding: 12px 4px 9px;
    border: 0;
    border-radius: 12px;
    background: var(--color-fill);
    color: var(--color-text);
    cursor: pointer;
    box-shadow: inset 0 0 0 1px transparent;
    transition: box-shadow var(--dur-fast) var(--ease-out);
  }
  .tile.on {
    background: var(--color-primary-soft);
    box-shadow: inset 0 0 0 2px var(--color-primary);
  }
  .tile:focus-visible {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .aa {
    font-size: 22px;
    line-height: 1;
  }
  .nm {
    font-size: 12px;
    color: var(--color-text-2);
  }
</style>
