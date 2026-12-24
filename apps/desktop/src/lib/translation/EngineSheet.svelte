<script lang="ts">
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import DeviceModels from './DeviceModels.svelte';
  import KeyEditor from './KeyEditor.svelte';

  /** "Change" on the engine row: the models for On device, the provider and key for My AI key. */
  let { open = $bindable(false), mode }: { open?: boolean; mode: 'online' | 'device' | 'key' | string } =
    $props();
</script>

<Sheet
  bind:open
  label={mode === 'key' ? 'My AI key' : mode === 'device' ? 'On device' : 'Online'}
  width={560}
>
  {#if mode === 'key'}
    <h2>My AI key</h2>
    <p class="lead">
      Use your own ChatGPT, Claude, Gemini, DeepL or any OpenAI-compatible service, or a model on this
      computer.
    </p>
    <KeyEditor onsaved={() => (open = false)} />
  {:else if mode === 'device'}
    <h2>On device</h2>
    <DeviceModels />
  {:else}
    <h2>Online</h2>
    <p class="lead">
      Free translation through Google's web endpoint. The text goes to Google; nothing else. If it is busy or
      refused, try On device or your own AI key.
    </p>
  {/if}
</Sheet>

<style>
  h2 {
    margin: 0 0 6px;
    font: 700 19px/1.2 var(--font-sans);
  }
  .lead {
    margin: 0 0 16px;
    color: var(--color-text-2);
    font-size: 13.5px;
  }
</style>
