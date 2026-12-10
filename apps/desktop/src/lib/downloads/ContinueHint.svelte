<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';
  import { continueOnApi } from '$lib/continueOn/api';
  import { commands, type ContinueHint } from '$lib/ipc/bindings';
  import { isTauri } from '$lib/platform';
  import { continueOn } from '$lib/continueOn/store.svelte';
  import { account } from '$lib/account/store.svelte';
  import { showsContinueOn } from '$lib/continueOn/format';
  import { downloads } from './store.svelte';

  /**
   * Device attribution from folder sync (iOS `WatchPositionSync.hint` / the manga page's hint): where another
   * device left off, "Continue at 12:31 · iPhone · 5 min ago". Click opens it there. It takes the newest of the
   * folder-sync hint and the live now-playing record of the signed-in account (Continue on) for this title.
   */
  let { kind, id, onopen }: { kind: 'manga' | 'media'; id: number; onopen: (targetId: number) => void } =
    $props();
  let hint = $state<ContinueHint | null>(null);

  $effect(() => {
    void downloads.sync?.lastSync;
    void continueOn.cards;
    const live = showsContinueOn(true, account.status);
    if (!isTauri) return;
    let alive = true;
    void Promise.all([
      commands.syncHint(kind, id).catch(() => null),
      (live ? continueOnApi.hint(kind, id) : Promise.resolve(null)).catch(() => null),
    ]).then(([folder, live]) => {
      if (alive) hint = newest(folder, live);
    });
    return () => {
      alive = false;
    };
  });

  /** The later of the two hints (`updatedAt`); the live one wins a tie. */
  function newest(a: ContinueHint | null, b: ContinueHint | null): ContinueHint | null {
    if (!a || !b) return a ?? b;
    return (b.updatedAt ?? 0) >= (a.updatedAt ?? 0) ? b : a;
  }

  const ago = (ms: number) => {
    const min = Math.round((Date.now() - ms) / 60000);
    if (min < 1) return 'just now';
    if (min < 60) return `${min} min ago`;
    if (min < 1440) return `${Math.round(min / 60)} h ago`;
    return `${Math.round(min / 1440)} d ago`;
  };
</script>

{#if hint}
  <button type="button" class="hint" onclick={() => hint && onopen(hint.targetId)}>
    <Icon name="cloud" size={14} />
    <span>{hint.label} · {ago(hint.updatedAt ?? 0)}</span>
  </button>
{/if}

<style>
  .hint {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    margin-top: 10px;
    padding: 6px 12px;
    border-radius: 999px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 13px;
    font-weight: 500;
    transition: background var(--dur-fast);
  }
  .hint:hover {
    background: var(--color-hover);
    color: var(--color-text);
  }
</style>
