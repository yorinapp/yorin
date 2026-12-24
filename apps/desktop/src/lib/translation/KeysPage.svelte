<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import ProviderLogo from './ProviderLogo.svelte';
  import { translation } from './store.svelte';
  import type { ProviderInfo } from './types';

  /** Settings › Translation › My AI keys (`tr2-i-keys`): the keys added first, then the providers to add one for. */
  let { onedit }: { onedit: (providerId: string) => void } = $props();

  const s = $derived(translation.settings!);
  const added = $derived(
    translation.providers.filter(
      (p) => translation.keys[p.id]?.hasKey || (p.key === 'none' && s.provider === p.id),
    ),
  );
  const more = $derived(translation.providers.filter((p) => !added.includes(p)));
  const blurb = (p: ProviderInfo) =>
    p.key === 'none'
      ? 'Runs on this computer, no key needed'
      : p.freeTier
        ? 'Has a free tier'
        : p.mode === 'online'
          ? 'Translation service'
          : 'Your own key';
</script>

<div class="stack">
  {#if added.length}
    <Group header="Added">
      {#each added as p (p.id)}
        <ListRow
          title={p.name}
          subtitle={p.key === 'none'
            ? 'On this computer'
            : `••••${translation.keys[p.id]?.last4 ?? ''} · ${s.provider === p.id ? s.model || p.defaultModel : p.defaultModel}`}
          onclick={() => onedit(p.id)}
        >
          {#snippet leading()}<ProviderLogo id={p.id} name={p.name} />{/snippet}
          {#snippet trailing()}
            <span class="added"><Icon name="check" size={15} stroke={2.6} /> Added</span>
          {/snippet}
        </ListRow>
      {/each}
    </Group>
  {/if}
  <Group
    header="Add a key"
    footer="Keys are kept in the system keyring. Yorin has none of its own: the text goes to the service you choose."
  >
    {#each more as p (p.id)}
      <ListRow title={p.name} subtitle={blurb(p)} onclick={() => onedit(p.id)}>
        {#snippet leading()}<ProviderLogo id={p.id} name={p.name} />{/snippet}
        {#snippet trailing()}<Button size="sm" variant="secondary" tabindex={-1}>Add</Button>{/snippet}
      </ListRow>
    {/each}
  </Group>
</div>

<style>
  .stack {
    display: flex;
    flex-direction: column;
    gap: 22px;
  }
  .added {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    color: var(--color-success);
    font-size: 13px;
    font-weight: 600;
  }
</style>
