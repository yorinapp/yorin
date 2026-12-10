<script lang="ts">
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import type { NovelOpdsServer } from './api';
  import { novelsApi } from './index';
  import { OPDS_PRESETS, presetOf, presetUrl, validateAddress, type OpdsPresetId } from './opds';

  /**
   * Add (or edit) a book server: Calibre-Web, Kavita, Komga, Standard Ebooks or any OPDS catalog. The password is
   * kept in the system keychain; a saved one is never shown, and a blank field keeps it. `server` edits that
   * server (a changed address or username makes it a new one in the core, with the password carried along).
   */
  let {
    open = $bindable(false),
    server = null,
    draft = null,
    onsaved,
  }: {
    open?: boolean;
    server?: NovelOpdsServer | null;
    /** A server another device has (setup from your account): name, address and username, no password. */
    draft?: { name: string; url: string; user: string } | null;
    onsaved?: (s: NovelOpdsServer) => void;
  } = $props();

  let preset = $state<OpdsPresetId>('calibre');
  let name = $state('');
  let address = $state('');
  let key = $state('');
  let user = $state('');
  let password = $state('');
  let clearPassword = $state(false);
  let saving = $state(false);
  let problem = $state<string | null>(null);

  const p = $derived(presetOf(preset));
  const url = $derived(presetUrl(preset, address, key));
  const editing = $derived(!!server);

  let wasOpen = false;
  $effect(() => {
    if (open && !wasOpen) {
      // Editing shows the saved catalog address as it is.
      preset = server || draft ? 'custom' : 'calibre';
      name = server?.name ?? draft?.name ?? '';
      address = server?.url ?? draft?.url ?? '';
      key = '';
      user = server?.user ?? draft?.user ?? '';
      password = '';
      clearPassword = false;
      problem = null;
    }
    wasOpen = open;
  });

  // The Standard Ebooks feed is fixed, and its username is an e-mail.
  const canSave = $derived(!!url && (preset !== 'standard' || !!user.trim()));

  async function save() {
    problem = validateAddress(url);
    if (problem || !url) return;
    saving = true;
    try {
      const sent = clearPassword ? '' : password === '' ? (server ? null : '') : password;
      const done = await novelsApi.opdsServerSave(server?.sourceId ?? null, name, url, user, sent);
      password = '';
      open = false;
      onsaved?.(done.server);
      if (done.warning) {
        ui.toast({
          title: `${done.server.name} saved, but it didn’t answer`,
          detail: done.warning,
          tone: 'danger',
        });
      } else {
        ui.toast({ title: `${done.server.name} ${editing ? 'saved' : 'added'}`, tone: 'success' });
      }
    } catch (e) {
      problem = errorText(e);
    } finally {
      saving = false;
    }
  }
</script>

<Sheet bind:open label={editing ? 'Edit server' : 'Add a book server'} width={580}>
  <form
    class="sheet"
    onsubmit={(e) => {
      e.preventDefault();
      void save();
    }}
  >
    <h2 class="t-title3">{editing ? 'Edit server' : 'Add a book server'}</h2>
    {#if !editing}
      <Segmented
        label="Server"
        bind:value={preset}
        options={OPDS_PRESETS.map((x) => ({ value: x.id, label: x.label }))}
      />
    {/if}
    <p class="t-2">{p.note}</p>

    <label class="field">
      <span>Name (optional)</span>
      <input
        bind:value={name}
        placeholder={p.label === 'Other' ? 'My library' : p.label}
        spellcheck="false"
      />
    </label>
    {#if preset !== 'standard'}
      <label class="field">
        <span>{p.addressLabel}</span>
        <input
          bind:value={address}
          placeholder={p.addressHint}
          autocomplete="url"
          spellcheck="false"
          aria-invalid={!!problem}
          data-autofocus
        />
      </label>
    {/if}
    {#if p.needsKey}
      <label class="field">
        <span>API key</span>
        <input bind:value={key} placeholder="Copy it from Kavita" autocomplete="off" spellcheck="false" />
      </label>
    {/if}
    <label class="field">
      <span>{p.userLabel}{preset === 'standard' ? '' : ' (optional)'}</span>
      <input
        bind:value={user}
        type={preset === 'standard' ? 'email' : 'text'}
        placeholder={preset === 'standard' ? 'you@example.org' : ''}
        autocomplete="username"
        spellcheck="false"
      />
    </label>
    <label class="field">
      <span>{p.passwordLabel}{preset === 'standard' ? '' : ' (optional)'}</span>
      <input
        type="password"
        bind:value={password}
        placeholder={server?.hasPassword ? 'Saved in the keychain. Leave empty to keep it' : ''}
        autocomplete="current-password"
        disabled={clearPassword}
      />
    </label>
    {#if server?.hasPassword}
      <label class="check">
        <input type="checkbox" bind:checked={clearPassword} />
        <span>Remove the saved password</span>
      </label>
    {/if}

    {#if problem}<p class="err" role="alert">{problem}</p>{/if}
    <Button type="submit" variant="mode" full loading={saving} disabled={!canSave}>
      {editing ? 'Save' : 'Add server'}
    </Button>
    <p class="foot">
      Yorin asks only the server you add. The password stays in the system keychain, is sent only to that
      server, and is never put in a backup.
    </p>
  </form>
</Sheet>

<style>
  .sheet {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .field {
    display: flex;
    flex-direction: column;
    gap: 5px;
    font-size: 12.5px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .field input {
    height: 36px;
    padding: 0 12px;
    border: none;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    color: var(--color-text);
    font-size: 14px;
    font-weight: 400;
  }
  .field input[aria-invalid='true'] {
    box-shadow: 0 0 0 1.5px var(--color-danger);
  }
  .field input:disabled {
    opacity: 0.5;
  }
  .check {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .err {
    margin: 0;
    color: var(--color-danger);
    font-size: 13px;
  }
  .foot {
    margin: 0;
    font-size: 12px;
    color: var(--color-text-2);
    padding: 0 6px;
  }
</style>
