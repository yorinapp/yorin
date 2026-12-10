<script lang="ts">
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  // Installs the Tauri API sources when running in the app (side effect of the API module).
  import '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import NovelReader from '$lib/novels/NovelReader.svelte';

  /**
   * The full-window novel reader, outside the shell: `/novel-reader?chapter=<id>` (and `&page=<n>`, 1-based, to
   * open a PDF at that page). Read once: the reader moves between chapters itself and mirrors the chapter in the
   * URL.
   */
  const chapterId = Number(page.url.searchParams.get('chapter') ?? 0);
  const pageParam = Number(page.url.searchParams.get('page') ?? 0);
  const startPage = Number.isFinite(pageParam) && pageParam >= 1 ? Math.floor(pageParam) - 1 : null;

  function onchapter(id: number) {
    const url = new URL(page.url.href);
    url.searchParams.set('chapter', String(id));
    url.searchParams.delete('page');
    void goto(url, { shallow: true, replace: true });
  }

  function leave() {
    if (history.length > 1) history.back();
    else void goto('/');
  }
</script>

<!-- A failure inside the reader never reaches the framework's error page: the book is closed, the app is not. -->
<svelte:boundary onerror={(e) => console.error('novel reader:', e)}>
  <NovelReader {chapterId} {startPage} {onchapter} />
  {#snippet failed(_error, reset)}
    <div class="failed" role="alert">
      <Icon name="alert" size={26} />
      <h1>Couldn't open this book</h1>
      <p>Something went wrong while showing it. Your place is saved.</p>
      <div class="acts">
        <Button variant="mode" onclick={reset}>Try again</Button>
        <Button variant="ghost" onclick={leave}>Back</Button>
      </div>
    </div>
  {/snippet}
</svelte:boundary>

<style>
  .failed {
    position: fixed;
    inset: 0;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 12px;
    padding: 24px;
    text-align: center;
    background: var(--color-bg);
    color: var(--color-text);
    font-family: var(--font-sans);
  }
  h1 {
    margin: 0;
    font: 650 20px var(--font-sans);
  }
  p {
    margin: 0;
    max-width: 420px;
    font: 500 15px/1.5 var(--font-sans);
    opacity: 0.75;
  }
  .acts {
    display: flex;
    gap: 8px;
    margin-top: 8px;
  }
</style>
