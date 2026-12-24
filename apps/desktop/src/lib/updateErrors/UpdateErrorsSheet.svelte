<script lang="ts">
  import { goto } from '$app/navigation';
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Cover from '$lib/manga/Cover.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { libraryTitle } from '$lib/tracking/titles';
  import { canMigrate, headerText, reasonIcons, reasonText } from './format';
  import { updateErrors } from './store.svelte';
  import type { UpdateError, UpdateScope } from './types';

  /**
   * "Update errors": the titles the last library update could not update, with their source and reason. Retry updates
   * one title again; a title its source lost offers Migrate instead. Retry all tries every one again.
   */
  let { open = $bindable(false), scope }: { open?: boolean; scope: UpdateScope } = $props();

  const data = $derived(updateErrors.get(scope));
  const key = (e: UpdateError) => `${e.library}:${e.id}`;
  let busy = $state<string[]>([]);
  const retrying = $derived(busy.length > 0);

  $effect(() => {
    if (open) void updateErrors.load(scope);
  });

  async function retry(list: UpdateError[]) {
    if (!list.length || retrying) return;
    busy = list.map(key);
    try {
      await updateErrors.retry(
        scope,
        list.map((e) => ({ library: e.library, id: e.id })),
      );
      const left = updateErrors.get(scope).items.length;
      if (left === 0) ui.toast({ title: 'Everything updated', tone: 'success' });
    } catch (e) {
      ui.toast({ title: 'Could not retry', detail: errorText(e), tone: 'danger' });
    } finally {
      busy = [];
    }
  }

  function migrate(e: UpdateError) {
    open = false;
    void goto(`/migrate/manga/${e.id}`);
  }

  const title = (e: UpdateError) =>
    libraryTitle(e.title, e.library === 'manga' ? 'manga' : e.library === 'novel' ? 'novels' : null);
</script>

<Sheet bind:open label="Update errors" width={860}>
  <div class="c">
    <h2 class="t-title3">Update errors</h2>
    <p class="t-2 t-footnote sub">{headerText(data.items.length, data.finishedAt)}</p>

    {#if data.items.length === 0}
      <EmptyState
        icon="check"
        title="No errors in the last update"
        message="Everything in your library updated."
      />
    {:else}
      <div class="table" role="table" aria-label="Titles that could not update">
        <div class="head" role="row">
          <span role="columnheader">Title</span>
          <span role="columnheader">Source</span>
          <span role="columnheader">Reason</span>
          <span role="columnheader" class="actcol"><span class="sr">Action</span></span>
        </div>
        {#each data.items as e (key(e))}
          {@const working = busy.includes(key(e))}
          <div class="row" role="row">
            <span class="who" role="cell">
              <span class="thumb"><Cover src={e.coverUrl} seed={String(e.id)} title={title(e)} /></span>
              <span class="name">{title(e)}</span>
            </span>
            <span class="src t-2" role="cell">{e.sourceName || '—'}</span>
            <span class="why t-2" role="cell" title={e.message}>
              <Icon name={reasonIcons[e.reason]} size={14} stroke={2} />
              <span class="clamp-1">{reasonText(e)}</span>
            </span>
            <span class="act" role="cell">
              {#if canMigrate(e)}
                <Button size="sm" variant="secondary" disabled={retrying} onclick={() => migrate(e)}>
                  Migrate
                </Button>
              {:else}
                <Button
                  size="sm"
                  variant="secondary"
                  loading={working}
                  disabled={retrying}
                  onclick={() => void retry([e])}
                >
                  Retry
                </Button>
              {/if}
            </span>
          </div>
        {/each}
      </div>
    {/if}

    <div class="foot">
      <p class="t-2 t-footnote note">
        {data.items.some(canMigrate)
          ? 'Titles missing from their source can be moved to another with Migrate.'
          : ''}
      </p>
      <Button variant="secondary" onclick={() => (open = false)}>Close</Button>
      {#if data.items.length}
        <Button
          variant="primary"
          icon="refresh"
          loading={retrying && busy.length === data.items.length}
          disabled={retrying}
          onclick={() => void retry(data.items)}
        >
          Retry all
        </Button>
      {/if}
    </div>
    <span class="x"><IconButton icon="close" label="Close" onclick={() => (open = false)} /></span>
  </div>
</Sheet>

<style>
  .c {
    position: relative;
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  .x {
    position: absolute;
    top: 0;
    right: 0;
  }
  .sub {
    margin: 0 0 8px;
  }
  .table {
    display: flex;
    flex-direction: column;
    max-height: 52vh;
    overflow-y: auto;
  }
  .head,
  .row {
    display: grid;
    grid-template-columns: minmax(0, 2.2fr) minmax(0, 1.4fr) minmax(0, 1.8fr) auto;
    align-items: center;
    gap: 16px;
    padding: 0 12px;
    text-align: left;
  }
  .head {
    height: 34px;
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.08em;
    text-transform: uppercase;
    color: var(--color-text-3);
  }
  .row {
    min-height: 62px;
    border-top: 0.5px solid var(--color-separator);
  }
  .who {
    display: flex;
    align-items: center;
    gap: 12px;
    min-width: 0;
  }
  .thumb {
    flex: none;
    width: 30px;
    height: 45px;
    border-radius: 6px;
    overflow: hidden;
    box-shadow: 0 0 0 0.5px var(--color-hairline);
  }
  .name {
    font-weight: 650;
    font-size: 14.5px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .src {
    font-size: 13.5px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .why {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 13.5px;
    min-width: 0;
  }
  .act {
    display: flex;
    justify-content: flex-end;
    min-width: 76px;
  }
  .actcol {
    min-width: 76px;
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
  }
  .foot {
    display: flex;
    align-items: center;
    gap: 10px;
    margin-top: 12px;
  }
  .note {
    flex: 1;
    margin: 0;
  }
</style>
