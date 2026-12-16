<script lang="ts">
  import Avatar from '$lib/contributors/Avatar.svelte';
  import { groupContributors, platformName, type Contributor } from '$lib/contributors/contributors';
  import { contributors } from '$lib/contributors/store.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { api } from '$lib/api';

  /** Settings › About › Contributors (docs/contributors.md): code, then ideas and reports; refreshed when the page opens. */
  const groups = $derived(groupContributors(contributors.people));
  $effect(() => void contributors.refresh());
</script>

{#snippet person(p: Contributor)}
  <ListRow
    title={p.name}
    subtitle={[`${p.handle} · ${platformName(p.platform)}`, ...p.contributions.map((c) => c.text)].join('\n')}
    chevron={false}
    onclick={p.url ? () => void api.openExternal(p.url!) : undefined}
  >
    {#snippet trailing()}{#if p.url}<Icon name="external" size={15} />{/if}{/snippet}
    {#snippet leading()}<Avatar name={p.name} src={p.avatar} />{/snippet}
  </ListRow>
{/snippet}

{#if groups.code.length}
  <Group header="Contributors · Code">
    {#each groups.code as p (p.id)}{@render person(p)}{/each}
  </Group>
{/if}
{#if groups.ideas.length}
  <Group
    header={groups.code.length ? 'Ideas and reports' : 'Contributors · Ideas and reports'}
    footer="Want to be listed? Send a pull request on GitHub, or an idea on Discord or Reddit."
  >
    {#each groups.ideas as p (p.id)}{@render person(p)}{/each}
  </Group>
{:else}
  <p class="foot t-footnote t-3">
    Want to be listed? Send a pull request on GitHub, or an idea on Discord or Reddit.
  </p>
{/if}

<style>
  .foot {
    padding: 0 4px;
  }
</style>
