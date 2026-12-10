<script lang="ts">
  import { goto } from '$app/navigation';
  import Badge from '$lib/ds/components/Badge.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Avatar from './Avatar.svelte';
  import { ago } from './format';
  import { accountApi } from './index';
  import { account } from './store.svelte';

  /** The Yorin account at the top of Settings (as on iOS and Android); it opens Settings › Yorin account. */
  let { active = false }: { active?: boolean } = $props();
  const s = $derived(account.status);
  const p = $derived(s?.profile ?? null);
  const signedIn = $derived(!!s?.enabled && !!s.signedIn);
  const name = $derived(p?.displayName || s?.email?.split('@')[0] || 'Yorin account');
  const needs = $derived(
    (account.setup?.result?.needsYou.length ?? 0) + (account.setup?.result?.failed.length ?? 0),
  );
  const failed = $derived(!!s?.sync.lastError && !s.sync.running);
  const paused = $derived(s?.beta === 'waitlist' || s?.beta === 'blocked');
  const line = $derived.by(() => {
    if (!s) return '';
    if (s.sync.running) return 'Syncing…';
    if (paused) return 'Sync paused';
    if (failed) return "Couldn't sync";
    return s.sync.lastSync ? `Synced ${ago(s.sync.lastSync)}` : 'Not synced yet';
  });

  $effect(() => {
    account.start();
  });

  const open = () => void goto('/settings/account');
  async function retry() {
    await account.run(() => accountApi.syncNow(), "Couldn't sync");
    await account.refresh();
  }
</script>

{#if s?.available}
  <div class="card" class:active>
    {#if signedIn}
      <a class="main" href="/settings/account" aria-current={active ? 'page' : undefined}>
        <Avatar {name} url={p?.avatarUrl} size={56} gradient />
        <span class="text">
          <span class="name">{name}</span>
          <span class="sub t-footnote t-2">Yorin account</span>
          <span class="sub t-footnote t-2">{line}</span>
          {#if needs > 0}<span class="badge">
              <Badge tone="primary">{needs} {needs === 1 ? 'needs' : 'need'} you</Badge>
            </span>{/if}
        </span>
        {#if !failed}<Icon name="forward" size={16} />{/if}
      </a>
      {#if failed}<Button size="sm" variant="secondary" onclick={retry}>Retry</Button>{/if}
    {:else}
      <div class="out">
        <span class="name">Yorin account</span>
        <span class="t-footnote t-2">Sync your library, progress and setup across devices.</span>
        <Button variant="primary" size="sm" onclick={open}>Sign in</Button>
      </div>
    {/if}
  </div>
{/if}

<style>
  .card {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 12px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    color: var(--color-text);
  }
  .card.active {
    box-shadow: 0 0 0 1.5px var(--color-primary);
  }
  .main {
    flex: 1;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 12px;
    border-radius: var(--radius-sm);
    color: inherit;
  }
  .main:hover .name {
    color: var(--color-primary);
  }
  .text {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .name {
    font-size: 17px;
    font-weight: 800;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .sub {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .badge {
    margin-top: 4px;
    align-self: flex-start;
  }
  .out {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 6px;
  }
  .out .name {
    max-width: 100%;
  }
</style>
