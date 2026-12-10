<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import { langName } from '$lib/media/languages';
  import Cover from '$lib/manga/Cover.svelte';
  import type { NovelPublication } from './api';
  import { authorLine, formatLine } from './opds';

  /**
   * One book of a catalog (an OPDS server, Project Gutenberg): cover, title, authors, language, what it comes as,
   * the blurb, and Add to library, which downloads the file. A book already added opens instead.
   */
  let {
    open = $bindable(false),
    publication,
    loading = false,
    adding = false,
    onadd,
    onopen,
  }: {
    open?: boolean;
    publication: NovelPublication | null;
    /** The details are still coming (Gutenberg asks for them when the sheet opens). */
    loading?: boolean;
    adding?: boolean;
    onadd: () => void;
    onopen: (novelId: number) => void;
  } = $props();

  const language = $derived(publication?.language ? langName(publication.language) : null);
  const facts = $derived(
    [language, publication?.formats.length ? formatLine(publication.formats) : null]
      .filter(Boolean)
      .join(' · '),
  );
</script>

<Sheet bind:open label={publication?.title ?? 'Book'} width={560}>
  {#if publication}
    <div class="book">
      <div class="art"><Cover src={publication.coverUrl} title={publication.title} kind="novel" /></div>
      <div class="info">
        <h2 class="t-title3">{publication.title}</h2>
        {#if publication.authors.length}<p class="by">{authorLine(publication.authors)}</p>{/if}
        {#if facts}<p class="facts">{facts}</p>{/if}
        <div class="blurb" aria-busy={loading}>
          {#if publication.summary}
            <p>{publication.summary}</p>
          {:else if loading}
            <span class="sk" style:width="92%"></span>
            <span class="sk" style:width="78%"></span>
            <span class="sk" style:width="60%"></span>
          {:else}
            <p class="none">No description.</p>
          {/if}
        </div>
        <div class="acts">
          {#if publication.inLibrary && publication.novelId}
            <Button variant="mode" icon="book" onclick={() => onopen(publication.novelId!)}>Open</Button>
            <span class="note">In your library</span>
          {:else}
            <Button
              variant="mode"
              icon="download"
              loading={adding}
              disabled={!publication.canDownload || loading}
              onclick={onadd}
            >
              Add to library
            </Button>
            {#if !publication.canDownload}
              <span class="note">No EPUB or PDF to download.</span>
            {:else if adding}
              <span class="note" aria-live="polite">Downloading…</span>
            {/if}
          {/if}
        </div>
      </div>
    </div>
  {/if}
</Sheet>

<style>
  .book {
    display: grid;
    grid-template-columns: 150px 1fr;
    gap: 22px;
    align-items: start;
  }
  .art {
    border-radius: var(--radius-md);
    overflow: hidden;
    box-shadow: var(--shadow-poster);
  }
  .info {
    display: flex;
    flex-direction: column;
    gap: 6px;
    min-width: 0;
  }
  .by {
    margin: 0;
    font-size: 14px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .facts {
    margin: 0;
    font-size: 12.5px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .blurb {
    margin: 8px 0 4px;
    max-height: 200px;
    overflow: auto;
    font-size: 14px;
    line-height: 1.5;
    color: var(--color-text);
  }
  .blurb p {
    margin: 0;
  }
  .none {
    color: var(--color-text-2);
  }
  .sk {
    display: block;
    height: 12px;
    margin: 6px 0;
    border-radius: 6px;
    background: var(--color-fill);
  }
  .acts {
    display: flex;
    align-items: center;
    gap: 12px;
    margin-top: 6px;
  }
  .note {
    font-size: 12.5px;
    color: var(--color-text-2);
  }
</style>
