<script lang="ts">
  import { goto } from '$app/navigation';
  import Button from '$lib/ds/components/Button.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import { ago } from './format';
  import { account } from './store.svelte';
  import { entryIcon, entryKind, failedLine, needsAction, needsLine, unavailableLine } from './setup';
  import type { SetupEntry } from './types';

  /**
   * "Set up from your account" (docs/design/setup-sync, the iOS sheet as a desktop dialog): what the last sync
   * did with the setup the account holds. Needs you, Failed (with Retry), then folded groups: what this
   * computer can't run, what is set up, and what was skipped here ("Don't set up here", this computer only).
   */
  const r = $derived(account.setup?.result ?? null);
  const total = $derived(r ? r.ready.length + r.needsYou.length + r.failed.length : 0);
  let showUnavailable = $state(false);
  let showReady = $state(false);
  let showSkipped = $state(false);
  let retrying = $state<string | null>(null);
  let skipping = $state<string | null>(null);

  async function skip(key: string, on: boolean) {
    skipping = key;
    await account.skipSetup(key, on);
    skipping = null;
  }

  async function retry(key: string | null) {
    retrying = key ?? '*';
    await account.retrySetup(key);
    retrying = null;
  }

  function act(e: SetupEntry) {
    const a = needsAction(e);
    if (!a) return;
    account.setupOpen = false;
    void goto(a.href);
  }

  const unavailableSummary = $derived.by(() => {
    if (!r) return '';
    const n = (pred: (e: SetupEntry) => boolean) => r.unavailable.filter(pred).length;
    const parts: string[] = [];
    const apks = n((e) => e.key.startsWith('ext:mihon-apk:') || e.key.startsWith('ext:aniyomi-apk:'));
    if (apks) parts.push(`${apks} Android ${apks === 1 ? 'extension' : 'extensions'}`);
    const rest = r.unavailable.length - apks;
    if (rest) parts.push(`${rest} other ${rest === 1 ? 'item' : 'items'}`);
    return parts.join(', ');
  });
  const readySummary = $derived.by(() => {
    if (!r) return '';
    const count = (kind: string) => r.ready.filter((e) => entryKind(e.key) === kind).length;
    const bits: [number, string, string][] = [
      [count('repo'), 'repo', 'repos'],
      [count('ext') + count('media') + count('nuvio'), 'source', 'sources'],
      [count('plugin'), 'plugin', 'plugins'],
      [count('addon'), 'add-on', 'add-ons'],
      [count('server'), 'server', 'servers'],
    ];
    return bits
      .filter(([n]) => n > 0)
      .map(([n, one, many]) => `${n} ${n === 1 ? one : many}`)
      .join(', ');
  });
</script>

{#snippet dismiss(e: SetupEntry)}
  <IconButton
    icon="close"
    size="sm"
    label="Don't set up here"
    disabled={skipping === e.key}
    onclick={() => skip(e.key, true)}
  />
{/snippet}

<Sheet
  bind:open={account.setupOpen}
  label="Set up from your account"
  width={560}
  padded={false}
  height="min(640px, 86vh)"
>
  <div class="dlg">
    <header>
      <h2 class="t-title3">Set up from your account</h2>
      {#if r}
        <p class="t-2">
          {r.ready.length} of {total} ready{r.at ? ` · ${ago(r.at)}` : ''}
        </p>
      {/if}
    </header>

    <div class="body">
      {#if !r}
        <p class="t-2 empty">Nothing to set up yet. It shows here after your next sync.</p>
      {/if}

      {#if r?.needsYou.length}
        <Group header="Needs you">
          {#each r.needsYou as e (e.key)}
            {@const a = needsAction(e)}
            <ListRow title={e.name} subtitle={needsLine(e)} icon={entryIcon(e.key)} color="orange">
              {#snippet trailing()}
                {#if a}
                  <Button size="sm" variant="secondary" onclick={() => act(e)}>{a.label}</Button>
                {/if}
                {@render dismiss(e)}
              {/snippet}
            </ListRow>
          {/each}
        </Group>
      {/if}

      {#if r?.failed.length}
        <Group header="Failed">
          {#each r.failed as e (e.key)}
            <ListRow title={e.name} subtitle={failedLine(e)} icon="alert" color="red">
              {#snippet trailing()}
                <Button
                  size="sm"
                  variant="secondary"
                  loading={retrying === e.key}
                  onclick={() => retry(e.key)}
                >
                  Retry
                </Button>
                {@render dismiss(e)}
              {/snippet}
            </ListRow>
          {/each}
        </Group>
      {/if}

      {#if r?.unavailable.length}
        <Group
          footer={showUnavailable
            ? 'Items this computer can’t run stay in your account, so your other devices keep them.'
            : undefined}
        >
          <ListRow
            title="Not on this device"
            subtitle={unavailableSummary}
            icon="monitor"
            color="gray"
            chevron
            onclick={() => (showUnavailable = !showUnavailable)}
          >
            {#snippet trailing()}<span class="count tabular">{r.unavailable.length}</span>{/snippet}
          </ListRow>
          {#if showUnavailable}
            {#each r.unavailable as e (e.key)}
              <ListRow title={e.name} subtitle={unavailableLine(e)}>
                {#snippet trailing()}{@render dismiss(e)}{/snippet}
              </ListRow>
            {/each}
          {/if}
        </Group>
      {/if}

      {#if r?.ready.length}
        <Group>
          <ListRow
            title="Set up"
            subtitle={readySummary}
            icon="check-circle"
            color="green"
            chevron
            onclick={() => (showReady = !showReady)}
          >
            {#snippet trailing()}<span class="count tabular">{r.ready.length}</span>{/snippet}
          </ListRow>
          {#if showReady}
            {#each r.ready as e (e.key)}
              <ListRow title={e.name} subtitle={entryKind(e.key) === 'repo' ? 'Repo' : undefined} />
            {/each}
          {/if}
        </Group>
      {/if}

      {#if r?.skipped?.length}
        <Group
          footer={showSkipped
            ? 'Skipped on this computer only. Your other devices still set them up.'
            : undefined}
        >
          <ListRow
            title="Skipped"
            subtitle="Not set up on this computer"
            icon="eye-off"
            color="gray"
            chevron
            onclick={() => (showSkipped = !showSkipped)}
          >
            {#snippet trailing()}<span class="count tabular">{r.skipped.length}</span>{/snippet}
          </ListRow>
          {#if showSkipped}
            {#each r.skipped as e (e.key)}
              <ListRow title={e.name}>
                {#snippet trailing()}
                  <Button
                    size="sm"
                    variant="secondary"
                    loading={skipping === e.key}
                    onclick={() => skip(e.key, false)}
                  >
                    Set up here
                  </Button>
                {/snippet}
              </ListRow>
            {/each}
          {/if}
        </Group>
      {/if}
    </div>

    <footer>
      {#if r?.failed.length}
        <Button variant="ghost" loading={retrying === '*'} onclick={() => retry(null)}>Retry all</Button>
      {/if}
      <Button variant="primary" data-autofocus onclick={() => (account.setupOpen = false)}>Done</Button>
    </footer>
  </div>
</Sheet>

<style>
  .dlg {
    display: flex;
    flex-direction: column;
    height: 100%;
    min-height: 0;
  }
  header {
    padding: 22px 24px 10px;
  }
  header p {
    margin: 4px 0 0;
  }
  .body {
    flex: 1;
    min-height: 0;
    overflow-y: auto;
    display: flex;
    flex-direction: column;
    gap: 18px;
    padding: 8px 24px 18px;
  }
  .empty {
    margin: 24px 0;
    text-align: center;
  }
  .count {
    color: var(--color-text-2);
    font-size: 15px;
  }
  footer {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
    padding: 12px 24px 18px;
    border-top: 1px solid var(--color-hairline);
  }
</style>
