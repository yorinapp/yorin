<script lang="ts">
  import { page } from '$app/state';
  import SeriesList from '$lib/migrate/SeriesList.svelte';
</script>

{#key page.params.source}
  <SeriesList sourceId={page.params.source ?? ''} />
{/key}
