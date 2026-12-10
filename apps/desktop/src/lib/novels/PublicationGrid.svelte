<script lang="ts">
  import type { MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import type { NovelPublication } from './api';
  import { authorLine } from './opds';

  /**
   * A grid of catalog books (OPDS server, Project Gutenberg). A click opens the book's sheet; right-click adds it to
   * the library or opens it. Books already in the library say so.
   */
  let {
    items,
    onopen,
    onadd,
    onread,
  }: {
    items: NovelPublication[];
    onopen: (p: NovelPublication) => void;
    onadd: (p: NovelPublication) => void;
    onread: (novelId: number) => void;
  } = $props();

  const menuOf = (p: NovelPublication) => (): MenuItem[] => [
    { label: 'Details', icon: 'forward', run: () => onopen(p) },
    p.inLibrary && p.novelId
      ? { label: 'Open', icon: 'book', run: () => onread(p.novelId!) }
      : { label: 'Add to library', icon: 'download', disabled: !p.canDownload, run: () => onadd(p) },
  ];
</script>

<div class="grid">
  {#each items as p (p.id)}
    <!-- The card is a link in the grids that open a title page; here a click opens the sheet. -->
    <div
      onclickcapture={(e) => {
        e.preventDefault();
        e.stopPropagation();
        onopen(p);
      }}
      role="presentation"
    >
      <MangaCard
        id={p.id}
        kind="novels"
        title={p.title}
        thumbnailUrl={p.coverUrl}
        href="#"
        subtitle={authorLine(p.authors) || undefined}
        inLibrary={p.inLibrary}
        menu={menuOf(p)}
      />
    </div>
  {/each}
</div>

<style>
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 26px 22px;
  }
</style>
