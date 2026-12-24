<script lang="ts">
  import { api } from '$lib/api';
  import Shelf from '$lib/components/Shelf.svelte';
  import type { ModeId } from '$lib/ds/tokens/tokens.ts';
  import type { PosterKind } from '$lib/ds/components/poster';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { mangaHref } from '$lib/manga/stores.svelte';
  import { mediaApi } from '$lib/media';
  import { mediaHref } from '$lib/media/format';
  import { covers } from '$lib/novels/covers.svelte';
  import { novelHref } from '$lib/novels/actions';
  import { novelsApi } from '$lib/novels';
  import { libraryTitle } from '$lib/tracking/titles';
  import { showAllRecent } from './recent-nav';
  import { addedLabel, recentlyAdded } from './recent';

  /**
   * Home's "Recently added" row: what joined this mode's library in the last 30 days, newest first (at most 20),
   * with "See all" opening the library sorted by date added. Hidden when nothing is recent.
   */
  let { mode }: { mode: ModeId } = $props();

  type Item = {
    key: string;
    id: number;
    title: string;
    cover: string | null;
    at: number;
    href: string;
    kind: PosterKind;
    novel?: { sourceId: string; coverUrl: string | null };
  };

  let items = $state<Item[]>([]);
  const now = $derived(Date.now());

  async function load(m: ModeId): Promise<Item[]> {
    if (m === 'manga') {
      const all = await api.library();
      return all.map((e) => ({
        key: `manga-${e.id}`,
        id: e.id,
        title: libraryTitle(e.title, 'manga'),
        cover: e.thumbnailUrl,
        at: e.dateAdded,
        href: mangaHref(e.id),
        kind: 'manga',
      }));
    }
    if (m === 'novels') {
      const all = await novelsApi.library();
      return all.map((e) => ({
        key: `novel-${e.id}`,
        id: e.id,
        title: e.title,
        cover: null,
        at: e.dateAdded,
        href: novelHref(e.id),
        kind: 'novels',
        novel: { sourceId: e.sourceId, coverUrl: e.coverUrl },
      }));
    }
    const all = await mediaApi.library(m);
    return all.map((e) => ({
      key: `media-${e.id}`,
      id: e.id,
      title: libraryTitle(e.title, e.kind),
      cover: e.thumbnailUrl,
      at: e.dateAdded,
      href: mediaHref(e.kind, e.id),
      kind: e.kind,
    }));
  }

  $effect(() => {
    const m = mode;
    let alive = true;
    const refresh = () =>
      void load(m)
        .then((all) => alive && (items = recentlyAdded(all, (i) => i.at, Date.now())))
        .catch(() => alive && (items = []));
    items = [];
    refresh();
    const offs = [
      api.onLibraryChanged(refresh),
      mediaApi.onLibraryChanged(refresh),
      novelsApi.onChanged(refresh),
    ];
    return () => {
      alive = false;
      offs.forEach((o) => void o.then((f) => f()));
    };
  });
</script>

{#if items.length}
  <Shelf
    title="Recently added"
    subtitle="Last 30 days"
    href="/library"
    linkLabel="See all"
    onall={() => showAllRecent(mode)}
  >
    {#each items as i (i.key)}
      <div class="cell" data-recent>
        <MangaCard
          id={i.id}
          title={i.title}
          kind={i.kind}
          thumbnailUrl={i.novel ? covers.cover(i.id, i.novel.sourceId, i.novel.coverUrl) : i.cover}
          onvisible={i.novel ? () => covers.visible(i.id, i.novel!.sourceId) : undefined}
          href={i.href}
          subtitle={addedLabel(i.at, now)}
        />
      </div>
    {/each}
  </Shelf>
{/if}

<style>
  .cell {
    flex: none;
    width: 168px;
  }
</style>
