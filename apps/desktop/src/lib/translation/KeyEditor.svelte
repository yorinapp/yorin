<script lang="ts">
  import { onMount } from 'svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import TextField from '$lib/ds/components/TextField.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { translationApi } from './index';
  import { failureText } from './format';
  import ProviderLogo from './ProviderLogo.svelte';
  import { translation } from './store.svelte';
  import type { LocalServer } from './types';

  /**
   * One provider of "My AI key": pick it, paste the key (kept in the system keyring, only its last four characters
   * show), pick or type the model, set the server address where the provider has one (Ollama, LM Studio, Other),
   * and Test. Saving makes it the engine in use.
   */
  let { onsaved }: { onsaved?: () => void } = $props();

  const s = $derived(translation.settings!);
  const provider = $derived(translation.provider(s.provider));
  const status = $derived(translation.keys[s.provider]);

  let key = $state('');
  let model = $state('');
  let baseUrl = $state('');
  let models = $state<string[]>([]);
  let modelsBusy = $state(false);
  let modelsNote = $state<string | null>(null);
  let local = $state<LocalServer[]>([]);
  let testing = $state(false);
  let testNote = $state<{ ok: boolean; text: string } | null>(null);

  function syncFrom() {
    model = s.model;
    baseUrl = s.baseUrl || (provider?.baseUrlEditable ? provider.baseUrl : '');
    key = '';
    models = [];
    modelsNote = null;
    testNote = null;
  }

  onMount(() => {
    syncFrom();
    void translationApi.detectLocal().then((l) => (local = l));
  });

  async function pickProvider(id: string) {
    await translation.save({ provider: id, model: '', baseUrl: '' });
    syncFrom();
    const found = local.find((l) => l.provider === id);
    if (found) {
      baseUrl = found.baseUrl;
      models = found.models;
      model = found.models[0] ?? '';
    }
  }

  async function loadModels() {
    modelsBusy = true;
    modelsNote = null;
    try {
      if (key.trim()) {
        await translation.setKey(s.provider, key.trim());
        key = '';
      }
      models = await translationApi.models(s.provider, baseUrl);
      if (models.length === 0) modelsNote = 'The provider listed no models. Type one.';
    } catch (e) {
      modelsNote = e instanceof Error ? e.message : String(e);
    } finally {
      modelsBusy = false;
    }
  }

  async function save(test: boolean) {
    if (key.trim()) {
      await translation.setKey(s.provider, key.trim());
      key = '';
    }
    await translation.save({
      mode: 'key',
      model: model.trim(),
      baseUrl: provider?.baseUrlEditable ? baseUrl.trim() : '',
    });
    if (test) await runTest();
    else onsaved?.();
  }

  async function runTest() {
    testing = true;
    testNote = null;
    try {
      const out = await translationApi.test(navigator.language);
      testNote = out.error
        ? { ok: false, text: failureText(out.error.code, out.error.message) }
        : { ok: true, text: `Works: “${out.results[0] ?? ''}”` };
    } finally {
      testing = false;
    }
  }

  async function removeKey() {
    await translation.setKey(s.provider, '');
    ui.toast({ title: 'Key removed', detail: provider?.name });
  }
</script>

{#if provider}
  <div class="editor">
    <div class="head">
      <ProviderLogo id={provider.id} name={provider.name} size={40} />
      <strong>{provider.name}</strong>
    </div>
    <label class="field">
      <span class="lbl">Provider</span>
      <select
        value={s.provider}
        onchange={(e) => void pickProvider(e.currentTarget.value)}
        aria-label="Provider"
      >
        {#each translation.providers as p (p.id)}
          <option value={p.id}>{p.name}{p.freeTier ? ' · free tier' : ''}</option>
        {/each}
      </select>
    </label>

    {#if provider.key !== 'none'}
      <div class="keyrow">
        <TextField
          label={provider.key === 'optional' ? 'API key (optional)' : 'API key'}
          type="password"
          autocomplete="off"
          spellcheck="false"
          placeholder={status?.hasKey ? `••••${status.last4}` : 'Paste your key'}
          bind:value={key}
          hint="Kept in the system keyring. It never leaves this computer except to {provider.name}."
        />
        {#if status?.hasKey}
          <Button size="sm" variant="ghost" onclick={() => void removeKey()}>Remove key</Button>
        {/if}
      </div>
      {#if provider.keyUrl}
        <p class="note">
          <a href={provider.keyUrl} target="_blank" rel="noreferrer">Get a key from {provider.name}</a>
        </p>
      {/if}
    {:else}
      <p class="note">
        {provider.name} runs on this computer: no key needed.
        {#if local.some((l) => l.provider === provider.id)}It is running now.{:else}Start it, then Detect.{/if}
      </p>
    {/if}

    {#if provider.baseUrlEditable}
      <TextField
        label="Server address"
        placeholder="http://localhost:11434/v1"
        bind:value={baseUrl}
        spellcheck="false"
      />
    {/if}

    {#if provider.id !== 'deepl'}
      <label class="field">
        <span class="lbl">Model</span>
        <input
          list="tr-models"
          bind:value={model}
          placeholder={provider.defaultModel || 'Type or pick a model'}
          spellcheck="false"
        />
        <datalist id="tr-models">
          {#each models as m (m)}<option value={m}></option>{/each}
        </datalist>
      </label>
      <div class="inline">
        {#if provider.hasModelList}
          <Button size="sm" variant="secondary" loading={modelsBusy} onclick={() => void loadModels()}>
            {models.length ? 'Reload models' : 'List models'}
          </Button>
        {/if}
        {#if modelsNote}<span class="note">{modelsNote}</span>{/if}
      </div>
    {/if}

    <div class="actions">
      <Button variant="secondary" loading={testing} onclick={() => void save(true)}>Save and test</Button>
      <Button variant="primary" onclick={() => void save(false)}>Use {provider.name}</Button>
    </div>
    {#if testNote}
      <p class="note" class:bad={!testNote.ok} role="status">
        <Icon name={testNote.ok ? 'check-circle' : 'circle-alert'} size={14} />
        {testNote.text}
      </p>
    {/if}
  </div>
{/if}

<style>
  .editor {
    display: grid;
    gap: 14px;
  }
  .head {
    display: flex;
    align-items: center;
    gap: 12px;
    font-size: 17px;
  }
  .field {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  .lbl {
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  select,
  input[list] {
    padding: 8px 10px;
    border: 1px solid var(--color-separator);
    border-radius: 9px;
    background: var(--color-fill);
    color: var(--color-text);
    font: inherit;
  }
  .keyrow {
    display: grid;
    gap: 6px;
  }
  .inline,
  .actions {
    display: flex;
    align-items: center;
    gap: 10px;
    flex-wrap: wrap;
  }
  .actions {
    justify-content: flex-end;
    margin-top: 4px;
  }
  .note {
    margin: 0;
    font-size: 12.5px;
    color: var(--color-text-2);
    display: flex;
    gap: 6px;
    align-items: center;
  }
  .note.bad {
    color: var(--color-danger);
  }
  .note a {
    color: var(--color-primary);
  }
</style>
