<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { describeRemoval, planRemoval, type ManageItem, type RemovalPlan } from './manage';

  /**
   * Confirms a removal. With repositories in it, "Also remove its N installed sources" (on by default);
   * names how many library titles use what goes (they stay in the library).
   */
  let {
    open = $bindable(false),
    selected,
    installed,
    titleCounts,
    onconfirm,
  }: {
    open?: boolean;
    selected: ManageItem[];
    installed: ManageItem[];
    titleCounts: Map<string, number>;
    onconfirm: (plan: RemovalPlan) => void;
  } = $props();

  let alsoSources = $state(true);
  $effect(() => {
    if (open) alsoSources = true;
  });

  const plan = $derived(planRemoval(selected, installed, alsoSources, titleCounts));
  const text = $derived(describeRemoval(plan));
  const repoWord = $derived(plan.repos.length === 1 ? 'its' : 'their');
</script>

<Sheet bind:open label={text.title} width={420}>
  <div class="c">
    <h2 class="t-title3">{text.title}</h2>
    {#if plan.repoSourceCount}
      <div class="also">
        <span>
          Also remove {repoWord}
          {plan.repoSourceCount === 1 ? 'installed source' : `${plan.repoSourceCount} installed sources`}
        </span>
        <Toggle label="Also remove the installed sources" bind:checked={alsoSources} />
      </div>
    {/if}
    {#if text.message}<p class="t-2">{text.message}</p>{/if}
    <div class="row">
      <Button variant="ghost" onclick={() => (open = false)}>Cancel</Button>
      <Button
        variant="danger"
        data-autofocus
        onclick={() => {
          open = false;
          onconfirm(plan);
        }}
      >
        {text.confirm}
      </Button>
    </div>
  </div>
</Sheet>

<style>
  .c {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .also {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 14px;
    border-radius: var(--radius-md, 12px);
    background: var(--color-fill);
    font-size: 14px;
  }
  .also span {
    flex: 1;
  }
  .row {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
  }
</style>
