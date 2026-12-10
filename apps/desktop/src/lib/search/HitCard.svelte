<script lang="ts">
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { mangaHref } from '$lib/manga/stores.svelte';
  import { cardHref, interceptOpen } from '$lib/media/open';
  import BookCard from '$lib/novels/BookCard.svelte';
  import BookSheet from '$lib/novels/BookSheet.svelte';
  import type { SearchHit } from './grouping';

  /** One search result poster: opens a library title, a source manga, or a provider's card. */
  let { hit, onopen }: { hit: SearchHit; onopen?: () => void } = $props();
  let bookOpen = $state(false);
</script>

{#if hit.type === 'media'}
  <div
    onclickcapture={(e) => {
      onopen?.();
      interceptOpen(hit.card)(e);
    }}
    role="presentation"
  >
    <MangaCard
      id={hit.key}
      title={hit.title}
      thumbnailUrl={hit.thumb}
      href={cardHref(hit.card)}
      subtitle={hit.caption ?? undefined}
      inLibrary={hit.card.inLibrary}
    />
  </div>
{:else if hit.type === 'manga'}
  <div onclickcapture={() => onopen?.()} role="presentation">
    <MangaCard
      id={hit.manga.id}
      title={hit.title}
      thumbnailUrl={hit.thumb}
      href={mangaHref(hit.manga.id)}
      inLibrary={hit.manga.inLibrary}
    />
  </div>
{:else if hit.type === 'novel'}
  <div onclickcapture={() => onopen?.()} role="presentation">
    <MangaCard
      kind="novels"
      id={hit.key}
      title={hit.title}
      thumbnailUrl={hit.thumb}
      href={hit.href}
      subtitle={hit.caption ?? undefined}
      inLibrary={hit.inLibrary}
    />
  </div>
{:else if hit.type === 'book'}
  <BookCard
    id={hit.key}
    title={hit.title}
    coverUrl={hit.thumb}
    subtitle={hit.caption ?? undefined}
    onopen={() => {
      onopen?.();
      bookOpen = true;
    }}
  />
  <BookSheet bind:open={bookOpen} book={hit.book} />
{:else}
  <div onclickcapture={() => onopen?.()} role="presentation">
    <MangaCard
      id={hit.key}
      title={hit.title}
      thumbnailUrl={hit.thumb}
      href={hit.href}
      subtitle={hit.caption ?? undefined}
    />
  </div>
{/if}
