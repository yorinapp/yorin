<script lang="ts">
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import type { NovelBrowserHost, NovelSetting } from './api';
  import { covers } from './covers.svelte';
  import { toggleIn } from './filters';
  import { novelsApi } from './index';

  /**
   * The settings of one plugin, from its declared `pluginSettings`: a row per key in declared order (Text, Switch,
   * Select, CheckboxGroup; unknown types are Text). A change is saved at once (a text field on blur or Enter);
   * Reset to defaults forgets every saved value. `onchanged` runs when the sheet closes after a change, so the
   * source can reload its list with the new values.
   */
  let {
    open = $bindable(false),
    sourceId,
    onchanged,
  }: { open?: boolean; sourceId: string; onchanged?: () => void } = $props();

  let list = $state<NovelSetting[] | null>(null);
  let hosts = $state<NovelBrowserHost[]>([]);
  let failure = $state<string | null>(null);
  let dirty = false;
  let wasOpen = false;

  $effect(() => {
    if (open) {
      wasOpen = true;
      dirty = false;
      list = null;
      hosts = [];
      failure = null;
      void novelsApi
        .browserHosts(sourceId)
        .then((h) => (hosts = h))
        .catch(() => (hosts = []));
      void novelsApi
        .sourceSettings(sourceId)
        .then((l) => (list = l))
        .catch((e) => (failure = errorText(e)));
    } else if (wasOpen) {
      wasOpen = false;
      if (dirty) onchanged?.();
    }
  });

  async function save(s: NovelSetting, value: unknown) {
    const before = s.value;
    s.value = value;
    try {
      await novelsApi.setSourceSetting(sourceId, s.key, value);
      dirty = true;
    } catch (e) {
      s.value = before;
      ui.toast({ title: `Couldn't save ${s.label}`, detail: errorText(e), tone: 'danger' });
    }
  }
  async function setCovers(catalogFirst: boolean) {
    try {
      await covers.setMode(sourceId, catalogFirst);
    } catch (e) {
      ui.toast({ title: 'Couldn’t save the covers setting', detail: errorText(e), tone: 'danger' });
    }
  }
  async function setHost(h: NovelBrowserHost, enabled: boolean) {
    const before = h.enabled;
    h.enabled = enabled;
    try {
      await novelsApi.setBrowserHost(sourceId, h.host, enabled);
      dirty = true;
    } catch (e) {
      h.enabled = before;
      ui.toast({ title: `Couldn't change ${h.host}`, detail: errorText(e), tone: 'danger' });
    }
  }
  async function reset() {
    try {
      await novelsApi.resetSourceSettings(sourceId);
      dirty = true;
      list = await novelsApi.sourceSettings(sourceId);
    } catch (e) {
      ui.toast({ title: 'Couldn’t reset the settings', detail: errorText(e), tone: 'danger' });
    }
  }
  const text = (v: unknown) => (v === null || v === undefined ? '' : String(v));
  const chosen = (v: unknown) => (Array.isArray(v) ? (v as string[]) : []);
</script>

<Sheet bind:open label="Source settings" width={480}>
  <div class="c">
    <h2 class="t-title3">Settings</h2>
    {#if failure}
      <p class="err" role="alert">{failure}</p>
    {:else if !list}
      <p class="t-2">Loading…</p>
    {:else}
      <div class="body">
        {#each list as s (s.key)}
          <div class="f">
            {#if s.type === 'Switch'}
              <div class="line">
                <span>{s.label}</span>
                <Toggle label={s.label} checked={!!s.value} onchange={(v) => void save(s, v)} />
              </div>
            {:else if s.type === 'Select'}
              <label class="line" for="ps-{s.key}">
                <span>{s.label}</span>
                <select
                  id="ps-{s.key}"
                  value={text(s.value)}
                  onchange={(e) => void save(s, e.currentTarget.value)}
                >
                  {#each s.options as o (o.value)}<option value={o.value}>{o.label}</option>{/each}
                </select>
              </label>
            {:else if s.type === 'CheckboxGroup'}
              <fieldset>
                <legend>{s.label}</legend>
                <div class="opts">
                  {#each s.options as o (o.value)}
                    {@const on = chosen(s.value).includes(o.value)}
                    <button
                      type="button"
                      role="checkbox"
                      aria-checked={on}
                      class="opt"
                      class:on
                      onclick={() => void save(s, toggleIn(chosen(s.value), o.value))}
                    >
                      {o.label}
                    </button>
                  {/each}
                </div>
              </fieldset>
            {:else}
              <label class="stack" for="ps-{s.key}">
                <span>{s.label}</span>
                <input
                  id="ps-{s.key}"
                  type="text"
                  value={text(s.value)}
                  onblur={(e) => {
                    if (e.currentTarget.value !== text(s.value)) void save(s, e.currentTarget.value);
                  }}
                  onkeydown={(e) => {
                    if (e.key === 'Enter') e.currentTarget.blur();
                  }}
                />
              </label>
            {/if}
          </div>
        {/each}
        <fieldset>
          <legend>Covers</legend>
          <p class="t-2 hint">
            Source uses this source's covers (the catalog's only when one is missing). Catalog first uses the
            cover of the matching Open Library, Google Books or AniList entry, and falls back to the source's.
            It looks each novel up once, a couple at a time, as its card appears.
          </p>
          <Segmented
            label="Covers"
            size="sm"
            options={[
              { value: 'source', label: 'Source' },
              { value: 'catalog', label: 'Catalog first' },
            ]}
            value={covers.catalogFirst(sourceId) ? 'catalog' : 'source'}
            onchange={(v) => void setCovers(v === 'catalog')}
          />
        </fieldset>
        {#if hosts.length}
          <fieldset>
            <legend>Load through browser</legend>
            <p class="t-2 hint">
              For a site whose check only passes in a real browser: its requests run in a hidden web view. The
              app turns this on by itself when a check keeps coming back.
            </p>
            {#each hosts as h (h.host)}
              <div class="line">
                <span>{h.host}</span>
                <Toggle
                  label="Load {h.host} through browser"
                  checked={h.enabled}
                  onchange={(v) => void setHost(h, v)}
                />
              </div>
            {/each}
          </fieldset>
        {/if}
      </div>
    {/if}
    <div class="row">
      <Button variant="ghost" disabled={!list} onclick={() => void reset()}>Reset to defaults</Button>
      <span class="sp"></span>
      <Button variant="mode" onclick={() => (open = false)}>Done</Button>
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
    font-weight: 600;
    padding: 0;
    margin-bottom: 6px;
  }
  .opts {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .opt {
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
  .hint {
    margin: 0 0 4px;
    font-size: 13px;
    line-height: 1.4;
  }
  .err {
    color: var(--color-danger);
    font-size: 14px;
    margin: 0;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 8px;
    margin-top: 12px;
  }
  .sp {
    flex: 1;
  }
</style>
