<script lang="ts">
  import { errorText } from '$lib/api';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { otherTitlesAllOn, otherTitlesExtensions } from './format';
  import { yorinServerApi } from './index';
  import type { ServerExtension } from './types';

  /**
   * Settings › Yorin server › CloudStream › "Use for other titles": the engine's extensions also look for streams of
   * films and series from search and other sources. A main switch turns them all on or off, with one switch per
   * installed extension below it. Hidden while the server isn't running or doesn't report the setting (an older engine).
   */
  let { running }: { running: boolean } = $props();

  let list = $state<ServerExtension[] | null>(null);
  let busy = $state(false);

  async function load() {
    try {
      list = otherTitlesExtensions(await yorinServerApi.repos());
    } catch {
      list = null;
    }
  }

  $effect(() => {
    if (running) void load();
    else list = null;
  });

  const allOn = $derived(otherTitlesAllOn(list ?? []));

  async function set(names: string[], on: boolean) {
    if (busy) return;
    busy = true;
    // Shown at once, put back when the server says no.
    const before = list;
    list = list?.map((e) => (names.includes(e.id) ? { ...e, useForOtherTitles: on } : e)) ?? null;
    try {
      await yorinServerApi.setOtherTitles(names, on);
    } catch (e) {
      list = before;
      ui.toast({ title: "Couldn't change it", detail: errorText(e), tone: 'danger' });
    } finally {
      busy = false;
    }
  }
</script>

{#if list && list.length}
  <section class="card">
    <div class="cap">CLOUDSTREAM</div>
    <div class="main">
      <span class="tile" aria-hidden="true">C</span>
      <div class="who">
        <div class="name">Use for other titles</div>
        <div class="foot">
          Also look for streams for films and series from search and other sources. Uses more data and
          battery.
        </div>
      </div>
      <Toggle
        label="Use for other titles"
        checked={allOn}
        disabled={busy}
        onchange={(on) =>
          void set(
            list!.map((e) => e.id),
            on,
          )}
      />
    </div>
    <ul class="exts">
      {#each list as e (e.id)}
        <li>
          <span class="letter" aria-hidden="true">{e.name.slice(0, 1)}</span>
          <span class="en">{e.name}</span>
          <Toggle
            label="Use {e.name} for other titles"
            checked={e.useForOtherTitles === true}
            disabled={busy}
            onchange={(on) => void set([e.id], on)}
          />
        </li>
      {/each}
    </ul>
  </section>
{/if}

<style>
  .card {
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    padding: 20px;
  }
  .cap {
    margin-bottom: 12px;
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.08em;
    color: var(--color-text-2);
  }
  .main {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  .tile {
    display: grid;
    place-items: center;
    flex: none;
    width: 36px;
    height: 36px;
    border-radius: 10px;
    color: #fff;
    font-size: 15px;
    font-weight: 800;
    background: linear-gradient(135deg, var(--sys-orange), var(--sys-red));
  }
  .who {
    flex: 1;
    min-width: 0;
  }
  .name {
    font-size: 14px;
    font-weight: 600;
  }
  .foot {
    margin-top: 2px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .exts {
    list-style: none;
    margin: 14px 0 0;
    padding: 0 0 0 50px;
  }
  .exts li {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 44px;
    border-top: 0.5px solid var(--color-separator);
  }
  .letter {
    display: grid;
    place-items: center;
    flex: none;
    width: 26px;
    height: 26px;
    border-radius: 8px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 12px;
    font-weight: 800;
  }
  .en {
    flex: 1;
    min-width: 0;
    font-size: 14px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
</style>
