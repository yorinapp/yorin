<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import { openMenu } from '$lib/manga/menu';
  import { langLabel } from './builders';
  import { langCode } from './languageGroups';

  /** A group's language button: the language it opens in, and a menu of the others. Plain text for one language. */
  let {
    name,
    current,
    languages,
    onpick,
  }: { name: string; current: string; languages: string[]; onpick: (lang: string) => void } = $props();

  function menu(e: MouseEvent) {
    openMenu(e, [
      { label: `Open ${name} in`, disabled: true, run: () => {} },
      ...languages.map((l) => ({
        label: langLabel(l),
        icon: langCode(l) === langCode(current) ? 'check' : undefined,
        run: () => onpick(l),
      })),
    ]);
  }
</script>

{#if languages.length > 1}
  <Button
    size="sm"
    variant="secondary"
    trailingIcon="chevron-down"
    onclick={menu}
    aria-label="Language of {name}: {langLabel(current)}"
  >
    {langLabel(current)}
  </Button>
{:else}
  <span class="one">{langLabel(current)}</span>
{/if}

<style>
  .one {
    font-size: 12px;
    color: var(--color-text-2);
    padding: 0 10px;
    white-space: nowrap;
  }
</style>
