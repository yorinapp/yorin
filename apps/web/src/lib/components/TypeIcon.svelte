<script lang="ts" module>
  export type TypeName = 'manga' | 'manhwa' | 'anime' | 'movie' | 'tv' | 'book' | 'novel';

  /**
   * Yorin's type icons: one set, one stroke weight, rounded line art in the style of the Discord banner's outline
   * objects (a manga page with panels, a film strip, a TV with a play triangle, an open and a closed book). 24×24 grid.
   */
  export const typePaths: Record<TypeName, string> = {
    // A page with a big panel on top and two below.
    manga: '<rect x="5" y="3" width="14" height="18" rx="2.5"/><path d="M5 10h14M12 10v11"/>',
    // A tall strip of stacked panels, made to scroll.
    manhwa: '<rect x="7" y="2.5" width="10" height="19" rx="2.5"/><path d="M7 8.5h10M7 15h10"/>',
    // A play button with a spark: shows that sparkle.
    anime: '<circle cx="11" cy="13" r="8"/><path d="M9.2 9.8v6.4l5.2-3.2z"/><path d="M19.5 3v4M17.5 5h4"/>',
    // A film strip.
    movie:
      '<rect x="3" y="5.5" width="18" height="13" rx="2.5"/><path d="M7.5 5.5v13M16.5 5.5v13M3 10h4.5M3 14h4.5M16.5 10H21M16.5 14H21"/>',
    // A TV with a play triangle.
    tv: '<rect x="3" y="4.5" width="18" height="12.5" rx="2.5"/><path d="M10.4 8.3v5.4l4.4-2.7zM8.5 20.5h7M12 17v3.5"/>',
    // An open book.
    book: '<path d="M12 6.5C10 5 7 4.6 3.5 5v13c3.5-.4 6.5 0 8.5 1.5 2-1.5 5-1.9 8.5-1.5V5c-3.5-.4-6.5 0-8.5 1.5zM12 6.5v13"/>',
    // A closed book with a spine and a bookmark.
    novel: '<rect x="5" y="3" width="14" height="18" rx="2.5"/><path d="M9 3v18M12.5 8h3.5M12.5 11.5h2.5"/>',
  };
</script>

<script lang="ts">
  let { name, size = 24, stroke = 1.7 }: { name: TypeName; size?: number; stroke?: number } = $props();
</script>

<svg
  width={size}
  height={size}
  viewBox="0 0 24 24"
  fill="none"
  stroke="currentColor"
  stroke-width={stroke}
  stroke-linecap="round"
  stroke-linejoin="round"
  aria-hidden="true"
  focusable="false"
>
  <!-- eslint-disable-next-line svelte/no-at-html-tags -- static paths from this file -->
  {@html typePaths[name]}
</svg>
