<script lang="ts">
  import '../app.css';
  import { onMount } from 'svelte';
  import { afterNavigate } from '$app/navigation';
  import { device } from '$lib/device.svelte.ts';
  import Footer from '$lib/components/Footer.svelte';
  import NightSky from '$lib/components/NightSky.svelte';
  import Header from '$lib/components/Header.svelte';
  import { observeReveals } from '$lib/reveal.ts';

  let { children, data } = $props();

  onMount(() => device.start());

  let stop: (() => void) | undefined;
  afterNavigate(() => {
    stop?.();
    stop = observeReveals();
  });
</script>

<NightSky />
<Header downloads={data.downloads} />
<main id="main">
  {@render children()}
</main>
<Footer />

<style>
  main {
    display: block;
    min-height: 60vh;
  }
</style>
