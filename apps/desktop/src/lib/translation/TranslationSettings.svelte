<script lang="ts">
  import { onMount } from 'svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import DeviceModels from './DeviceModels.svelte';
  import EngineSheet from './EngineSheet.svelte';
  import KeysPage from './KeysPage.svelte';
  import MangaOptions from './manga/MangaOptions.svelte';
  import Pick from './Pick.svelte';
  import { translationApi } from './index';
  import { size } from './format';
  import { AUTO, translation } from './store.svelte';
  import type { AiModel, DevicePair } from './types';

  /**
   * Settings › Translation (`tr2-d-settings`): the language and engine on top, what to translate (each kind opens its
   * options beside the list), the engines (AI keys, on-device models and languages) and the cache. The keys are the user's own:
   * Yorin has none.
   */
  type Page = 'subtitles' | 'books' | 'manga' | 'keys' | 'device';
  let page = $state<Page | null>('manga');
  let sheetOpen = $state(false);
  let cacheBytes = $state(0);
  let ready = $state(false);
  let pairs = $state<DevicePair[]>([]);
  let ai = $state<AiModel[]>([]);

  onMount(async () => {
    await translation.load();
    ready = true;
    cacheBytes = (await translationApi.cacheInfo()).bytes;
    pairs = await translationApi.devicePairs(false).catch(() => []);
    ai = await translationApi.aiModels().catch(() => []);
  });

  // The "On device" value follows downloads and deletes made on its page.
  $effect(() => {
    if (ready && page !== 'device') {
      void translationApi.aiModels().then(
        (m) => (ai = m),
        () => {},
      );
      void translationApi.devicePairs(false).then(
        (p) => (pairs = p),
        () => {},
      );
    }
  });

  const s = $derived(translation.settings);
  const modes = [
    { value: 'online', label: 'Online' },
    { value: 'device', label: 'On device' },
    { value: 'key', label: 'My AI key' },
  ];
  const keyCount = $derived(
    translation.providers.filter(
      (p) => translation.keys[p.id]?.hasKey || (p.key === 'none' && s?.provider === p.id),
    ).length,
  );
  const installed = $derived(pairs.filter((p) => p.installed));
  const modelsDone = $derived(ai.filter((m) => m.state === 'downloaded'));
  const deviceCount = $derived(installed.length + modelsDone.length);
  const deviceBytes = $derived(
    installed.reduce((n, p) => n + p.bytes, 0) + modelsDone.reduce((n, m) => n + m.bytes, 0),
  );
  const titles: Record<Page, string> = {
    subtitles: 'Subtitles',
    books: 'Books',
    manga: 'Manga & comics',
    keys: 'My AI keys',
    device: 'On device',
  };
  const booksShow: Record<string, string> = {
    translated: 'Translated',
    original: 'Original',
    both: 'Side by side',
  };

  async function clearCache() {
    cacheBytes = (await translationApi.clearCache()).bytes;
    ui.toast({ title: 'Translations cleared' });
  }
  async function editKey(id: string) {
    await translation.save({ provider: id });
    sheetOpen = true;
  }
</script>

{#if ready && s}
  <div class="split" class:two={!!page}>
    <div class="col">
      <Group>
        <ListRow title="Translate into">
          {#snippet trailing()}
            <Pick
              label="Translate into"
              value={s.target}
              options={[
                { value: '', label: `App language · ${translation.name(translation.appTarget)}` },
                ...translation.languages.map((l) => ({ value: l.code, label: l.name })),
              ]}
              onchange={(v) => void translation.save({ target: v })}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Translate from">
          {#snippet trailing()}
            <Pick
              label="Translate from"
              value={s.source}
              options={[
                { value: AUTO, label: 'Detect' },
                ...translation.languages.map((l) => ({ value: l.code, label: l.name })),
              ]}
              onchange={(v) => void translation.save({ source: v })}
            />
          {/snippet}
        </ListRow>
        <div class="engine">
          <Segmented
            label="Translate with"
            options={modes}
            value={s.mode}
            onchange={(v) => void translation.save({ mode: v })}
          />
          <p>{translation.engine().title} · {translation.engine().detail}</p>
        </div>
      </Group>

      <Group header="What to translate">
        <ListRow title="Subtitles" icon="film" color="orange" chevron onclick={() => (page = 'subtitles')} />
        <ListRow title="Books" icon="book" color="orange" chevron onclick={() => (page = 'books')}>
          {#snippet trailing()}<span class="val">{booksShow[s.booksShow] ?? ''}</span>{/snippet}
        </ListRow>
        <ListRow title="Manga & comics" icon="manga" color="blue" chevron onclick={() => (page = 'manga')} />
      </Group>

      <Group header="Engines">
        <ListRow title="My AI keys" icon="key" color="gray" chevron onclick={() => (page = 'keys')}>
          {#snippet trailing()}<span class="val">{keyCount} added</span>{/snippet}
        </ListRow>
        <ListRow
          title="On device"
          subtitle="AI models and languages"
          icon="download"
          color="green"
          chevron
          onclick={() => (page = 'device')}
        >
          {#snippet trailing()}
            <span class="val">{deviceCount} · {size(deviceBytes)}</span>
          {/snippet}
        </ListRow>
      </Group>

      <Group
        header="Storage"
        footer="Nothing is translated until you ask, from the player, a book or a page."
      >
        <button type="button" class="clear" onclick={() => void clearCache()}>
          <span>Clear translations</span>
          <span class="val">{size(cacheBytes)}</span>
        </button>
      </Group>
    </div>

    {#if page}
      <section class="col panel" aria-label={titles[page]}>
        <header>
          <button type="button" class="back" aria-label="Back" onclick={() => (page = null)}>
            <Icon name="back" size={18} stroke={2.2} />
          </button>
          <h2>{titles[page]}</h2>
        </header>
        {#if page === 'manga'}
          <MangaOptions />
        {:else if page === 'keys'}
          <KeysPage onedit={(id) => void editKey(id)} />
        {:else if page === 'device'}
          <DeviceModels />
        {:else if page === 'books'}
          <Group header="Books">
            <ListRow title="Show">
              {#snippet trailing()}
                <Pick
                  label="Show in books"
                  value={s.booksShow}
                  options={[
                    { value: 'translated', label: 'Translated' },
                    { value: 'original', label: 'Original' },
                    { value: 'both', label: 'Side by side' },
                  ]}
                  onchange={(v) => void translation.save({ booksShow: v })}
                />
              {/snippet}
            </ListRow>
            <ListRow
              title="Translate ahead"
              subtitle="Paragraphs after the one you are reading, done before you get there"
            >
              {#snippet trailing()}
                <Pick
                  label="Paragraphs ahead"
                  value={s.booksAhead}
                  options={[0, 1, 2, 3, 5, 8, 10].map((n) => ({ value: n, label: String(n) }))}
                  onchange={(v) => void translation.save({ booksAhead: +v })}
                />
              {/snippet}
            </ListRow>
          </Group>
        {:else}
          <Group header="Subtitles">
            <ListRow title="Show the translation when its first minutes are ready">
              {#snippet trailing()}
                <Toggle
                  label="Select when ready"
                  checked={s.subtitlesSelectWhenReady}
                  onchange={(v) => void translation.save({ subtitlesSelectWhenReady: v })}
                />
              {/snippet}
            </ListRow>
          </Group>
        {/if}
      </section>
    {/if}
  </div>

  <EngineSheet bind:open={sheetOpen} mode="key" />
{/if}

<style>
  .split {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    gap: 32px;
    align-items: start;
  }
  .col {
    display: flex;
    flex-direction: column;
    gap: 22px;
    min-width: 0;
  }
  .panel header {
    display: flex;
    align-items: center;
    gap: 6px;
  }
  .panel h2 {
    margin: 0;
    font: 800 22px/1.2 var(--font-sans);
  }
  .back {
    display: grid;
    place-items: center;
    width: 30px;
    height: 30px;
    border: 0;
    border-radius: 8px;
    background: transparent;
    color: var(--color-text-2);
    cursor: pointer;
  }
  .back:hover {
    background: var(--color-hover);
  }
  @media (min-width: 1020px) {
    .split.two {
      grid-template-columns: minmax(0, 0.95fr) minmax(0, 1.05fr);
    }
    .back {
      display: none;
    }
  }
  @media (max-width: 1019px) {
    /* Narrow: the page replaces the list, with a back button. */
    .split.two > .col:not(.panel) {
      display: none;
    }
  }
  .engine {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 4px 18px 14px;
  }
  .engine p {
    margin: 0;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .val {
    color: var(--color-text-2);
    font-size: 14px;
  }
  .clear {
    display: flex;
    justify-content: space-between;
    align-items: center;
    width: 100%;
    min-height: 54px;
    padding: 11px 18px;
    border: 0;
    background: none;
    color: var(--color-danger);
    font: inherit;
    font-size: 15px;
    cursor: pointer;
  }
  .clear:hover {
    background: var(--color-hover);
  }
</style>
