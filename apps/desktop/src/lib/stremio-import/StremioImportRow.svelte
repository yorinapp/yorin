<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import { accountLine } from './format';
  import { stremioImportApi } from './index';
  import StremioImportDialog from './StremioImportDialog.svelte';
  import { stremioImport } from './store.svelte';

  /**
   * Settings › Tracking › "Import from Stremio" (`docs/stremio-import.md`): "Sign in…" without a session, else the
   * account's email, when it last ran, "Import again" and "Disconnect". The dialog is the link, preview and result.
   */
  let open = $state(false);
  let confirming = $state(false);

  $effect(() => stremioImport.init());

  const account = $derived(stremioImport.snap?.account);
  const importing = $derived(stremioImport.snap?.phase === 'importing');

  function begin() {
    open = true;
    void stremioImportApi.begin();
  }

  function disconnect() {
    confirming = false;
    void stremioImportApi.disconnect();
  }
</script>

<ListRow
  title="Import from Stremio"
  icon="link"
  color="indigo"
  subtitle={importing
    ? `Importing… ${stremioImport.snap?.current ?? ''}`.trim()
    : account?.connected
      ? accountLine(account.email, account.lastImportAt)
      : 'Library, watch progress and add-ons. Yorin only reads.'}
>
  {#snippet trailing()}
    {#if importing}
      <Button size="sm" variant="secondary" onclick={() => (open = true)}>Show progress</Button>
    {:else if account?.connected}
      <Button size="sm" variant="secondary" onclick={begin}>Import again</Button>
      <Button size="sm" variant="ghost" onclick={() => (confirming = true)}>Disconnect</Button>
    {:else}
      <Button size="sm" variant="secondary" onclick={begin}>Sign in…</Button>
    {/if}
  {/snippet}
</ListRow>

<StremioImportDialog bind:open />

<Sheet bind:open={confirming} label="Disconnect Stremio" width={420}>
  <div class="confirm">
    <h2 class="t-title3">Disconnect Stremio?</h2>
    <p>This ends the session on Stremio and deletes its key from this computer. What you imported stays.</p>
    <div class="actions">
      <Button variant="secondary" data-autofocus onclick={() => (confirming = false)}>Cancel</Button>
      <Button variant="danger" onclick={disconnect}>Disconnect</Button>
    </div>
  </div>
</Sheet>

<style>
  .confirm {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  h2 {
    margin: 0;
  }
  p {
    margin: 0;
    font-size: 13.5px;
    color: var(--color-text-2);
  }
  .actions {
    display: flex;
    justify-content: flex-end;
    gap: 10px;
    margin-top: 4px;
  }
</style>
