<script lang="ts">
  import { page } from '$app/state';
  import SingleFlow from '$lib/migrate/SingleFlow.svelte';

  const id = $derived(Number(page.params.id));
</script>

<SingleFlow mangaId={id} quick={page.url.searchParams.get('quick') === '1'} />
