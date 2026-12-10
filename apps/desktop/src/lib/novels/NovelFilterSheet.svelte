<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import type { NovelFilterDef, NovelFilterOption, NovelFilterValues } from './api';
  import { currentValue, cycleX, toggleIn, withValue, type XValue } from './filters';
  import { novelsApi } from './index';

  /**
   * The filter sheet of a source, built from the plugin's filters (LNReader's types: Picker, Switch, Text,
   * CheckboxGroup, XCheckbox). `values` holds only what differs from the plugin's defaults.
   */
  let {
    open = $bindable(false),
    sourceId,
    defs,
    values,
    onapply,
  }: {
    open?: boolean;
    sourceId: string;
    defs: Record<string, NovelFilterDef>;
    values: NovelFilterValues;
    onapply: (v: NovelFilterValues) => void;
  } = $props();

  let draft = $state<NovelFilterValues>({});
  let suggestions = $state<Record<string, NovelFilterOption[]>>({});
  let timers: Record<string, ReturnType<typeof setTimeout>> = {};
  $effect(() => {
    if (open) {
      draft = structuredClone($state.snapshot(values));
      suggestions = {};
    }
  });

  const set = (key: string, v: unknown) => (draft = withValue(defs, draft, key, v));
  const val = (key: string) => currentValue(defs[key]!, draft, key);

  function suggest(key: string, text: string) {
    set(key, text);
    clearTimeout(timers[key]);
    if (text.trim().length < 2) {
      suggestions[key] = [];
      return;
    }
    timers[key] = setTimeout(() => {
      void novelsApi
        .filterSuggestions(sourceId, key, text)
        .then((s) => (suggestions[key] = s.slice(0, 6)))
        .catch(() => (suggestions[key] = []));
    }, 250);
  }
</script>

<Sheet bind:open label="Filters" width={480}>
  <div class="c">
    <h2 class="t-title3">Filters</h2>
    <div class="body">
      {#each Object.entries(defs) as [key, def] (key)}
        <div class="f">
          {#if def.type === 'Switch'}
            <div class="line">
              <span>{def.label}</span>
              <Toggle label={def.label} checked={!!val(key)} onchange={(v) => set(key, v)} />
            </div>
          {:else if def.type === 'Picker'}
            <label class="line" for="nf-{key}">
              <span>{def.label}</span>
              <select
                id="nf-{key}"
                value={String(val(key))}
                onchange={(e) => set(key, e.currentTarget.value)}
              >
                {#each def.options ?? [] as o (o.value)}<option value={o.value}>{o.label}</option>{/each}
              </select>
            </label>
          {:else if def.type === 'Text'}
            <label class="stack" for="nf-{key}">
              <span>{def.label}</span>
              <input
                id="nf-{key}"
                type="text"
                value={String(val(key) ?? '')}
                oninput={(e) =>
                  def.autocomplete ? suggest(key, e.currentTarget.value) : set(key, e.currentTarget.value)}
              />
            </label>
            {#if suggestions[key]?.length}
              <div class="sugg">
                {#each suggestions[key] as s (s.value)}
                  <button
                    type="button"
                    class="chip"
                    onclick={() => {
                      set(key, s.value);
                      suggestions[key] = [];
                    }}
                  >
                    {s.label}
                  </button>
                {/each}
              </div>
            {/if}
          {:else if def.type === 'CheckboxGroup'}
            <fieldset>
              <legend>{def.label}</legend>
              <div class="opts">
                {#each def.options ?? [] as o (o.value)}
                  {@const on = ((val(key) as string[] | undefined) ?? []).includes(o.value)}
                  <button
                    type="button"
                    role="checkbox"
                    aria-checked={on}
                    class="opt"
                    class:on
                    onclick={() => set(key, toggleIn(val(key) as string[] | undefined, o.value))}
                  >
                    {o.label}
                  </button>
                {/each}
              </div>
            </fieldset>
          {:else if def.type === 'XCheckbox'}
            <fieldset>
              <legend>{def.label}</legend>
              <div class="opts">
                {#each def.options ?? [] as o (o.value)}
                  {@const x = val(key) as XValue | undefined}
                  {@const inc = x?.include?.includes(o.value)}
                  {@const exc = x?.exclude?.includes(o.value)}
                  <button
                    type="button"
                    role="checkbox"
                    aria-checked={inc ? 'true' : exc ? 'mixed' : 'false'}
                    class="opt"
                    class:on={inc}
                    class:ex={exc}
                    onclick={() => set(key, cycleX(x, o.value))}
                  >
                    {exc ? 'Not ' : ''}{o.label}
                  </button>
                {/each}
              </div>
            </fieldset>
          {/if}
        </div>
      {/each}
    </div>
    <div class="row">
      <Button variant="ghost" onclick={() => (draft = {})}>Reset</Button>
      <span class="sp"></span>
      <Button variant="ghost" onclick={() => (open = false)}>Cancel</Button>
      <Button
        variant="mode"
        onclick={() => {
          open = false;
          onapply($state.snapshot(draft) as NovelFilterValues);
        }}
      >
        Apply
      </Button>
    </div>
  </div>
</Sheet>

<style>
  .c {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .body {
    display: flex;
    flex-direction: column;
    gap: 16px;
    max-height: 60vh;
    overflow: auto;
    padding-right: 4px;
  }
  .line {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    font-size: 14px;
  }
  .stack {
    display: flex;
    flex-direction: column;
    gap: 6px;
    font-size: 14px;
  }
  select,
  input[type='text'] {
    padding: 8px 10px;
    border-radius: var(--radius-sm);
    border: 1px solid var(--color-hairline);
    background: var(--color-fill);
    color: var(--color-text);
    font: inherit;
    font-size: 14px;
  }
  fieldset {
    border: none;
    padding: 0;
    margin: 0;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  legend {
    font-size: 14px;
    padding: 0;
    margin-bottom: 6px;
  }
  .opts,
  .sugg {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .opt,
  .chip {
    border: none;
    border-radius: var(--radius-pill);
    padding: 6px 12px;
    background: var(--color-fill);
    color: var(--color-text);
    font: 600 13px var(--font-sans);
    cursor: pointer;
  }
  .opt.on {
    background: var(--mode-accent);
    color: var(--mode-on);
  }
  .opt.ex {
    background: color-mix(in srgb, var(--color-danger) 18%, transparent);
    color: var(--color-danger);
  }
  .row {
    display: flex;
    align-items: center;
    gap: 8px;
    margin-top: 6px;
  }
  .sp {
    flex: 1;
  }
</style>
