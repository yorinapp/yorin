<script lang="ts">
  import MangaCard from '$lib/manga/MangaCard.svelte';

  /**
   * A poster that opens a sheet instead of a page (a catalogue book, a Gutenberg book): the grid card with its link
   * stopped, so a click, Enter or the context menu's open all call `onopen`.
   */
  let {
    id,
    title,
    coverUrl,
    subtitle,
    inLibrary = false,
    onopen,
  }: {
    id: string;
    title: string;
    coverUrl: string | null;
    subtitle?: string;
    inLibrary?: boolean;
    onopen: () => void;
  } = $props();
</script>

<div
  class="book-card"
  role="presentation"
  onclickcapture={(e) => {
    if (e.metaKey || e.ctrlKey || e.shiftKey) return;
    e.preventDefault();
    e.stopPropagation();
    onopen();
  }}
>
  <MangaCard {id} {title} kind="novels" thumbnailUrl={coverUrl} href="#book" {subtitle} {inLibrary} />
</div>
