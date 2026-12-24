<script lang="ts">
  import { onMount } from 'svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { aboutSize, downloadTotal, engineStatusLabel, parsePort, portHint, statusLine } from './format';
  import { yorinServerApi } from './index';
  import OtherTitles from './OtherTitles.svelte';
  import ServerRepositories from './ServerRepositories.svelte';
  import { yorinServer } from './store.svelte';
  import type { Access, EngineId } from './types';

  /**
   * Settings › Yorin server (`docs/design/yorin-server`: ys-DesktopSettings, ys-DesktopSettingsOff,
   * ys-DesktopFailed). One switch runs Mihon and CloudStream extensions on this computer for Yorin here and on other
   * devices; the rest is what the state asks for: what it is and the one download (off), progress (downloading),
   * engines and who can connect (running), the reason and Retry (failed).
   */
  onMount(() => yorinServer.follow());

  const v = $derived(yorinServer.view);
  const p = $derived(v?.prefs);
  const off = $derived(!!v && !p!.enabled && v.phase === 'off');
  const failed = $derived(v?.phase === 'failed');
  const busy = $derived(yorinServer.busy);

  // What the "off" screen will turn on.
  let pickMihon = $state(false);
  let pickCloudstream = $state(true);
  const total = $derived(v ? downloadTotal(v, pickMihon) : 0);
  const sizeWords = $derived(aboutSize(total));
  const needsDownload = $derived(v ? !v.installed : true);

  async function turnOn() {
    if (!(await yorinServer.configure({ mihon: pickMihon, cloudstream: pickCloudstream }))) return;
    await yorinServer.setEnabled(true);
  }

  // Log.
  let logOpen = $state(false);
  let logLines = $state<string[]>([]);
  async function toggleLog() {
    logOpen = !logOpen;
    if (logOpen) logLines = await yorinServerApi.log(200);
  }
  $effect(() => {
    // Keep an open log current while the status changes.
    void v?.log;
    if (logOpen) void yorinServerApi.log(200).then((l) => (logLines = l));
  });

  // Port and access key.
  let editPort = $state(false);
  let portText = $state('');
  const portOk = $derived(parsePort(portText) != null);
  function openPort() {
    portText = String(p?.port ?? 4610);
    editPort = true;
  }
  async function savePort() {
    const port = parsePort(portText);
    if (port == null) return;
    if (await yorinServer.configure({ port })) editPort = false;
  }
  let confirmReset = $state(false);
  async function resetKey() {
    confirmReset = false;
    if (await yorinServer.resetToken())
      ui.toast({ title: 'New access key made', detail: 'Connect your other devices again.' });
  }

  async function copyAddress(text: string) {
    try {
      await navigator.clipboard.writeText(text);
      ui.toast({ title: 'Address copied' });
    } catch {
      ui.toast({ title: "Couldn't copy the address", tone: 'danger' });
    }
  }

  const setAccess = (a: Access) => void yorinServer.configure({ access: a });
  function setEngine(id: EngineId, on: boolean) {
    void yorinServer.configure(id === 'mihon' ? { mihon: on } : { cloudstream: on });
  }
  const lastEngine = (id: EngineId) =>
    !!v && v.engines.filter((e) => e.enabled).length === 1 && v.engines.find((e) => e.id === id)!.enabled;

  function radioKeys(e: KeyboardEvent) {
    const order: Access[] = ['local', 'network'];
    const i = order.indexOf(p!.access);
    const down = e.key === 'ArrowDown' || e.key === 'ArrowRight';
    const up = e.key === 'ArrowUp' || e.key === 'ArrowLeft';
    if (!down && !up) return;
    const next = down ? Math.min(1, i + 1) : Math.max(0, i - 1);
    e.preventDefault();
    if (next !== i) setAccess(order[next]!);
    const radios = (e.currentTarget as HTMLElement).querySelectorAll<HTMLElement>('[role="radio"]');
    radios[next]?.focus();
  }
</script>

<div class="ys" data-state={v?.phase ?? 'loading'}>
  <p class="lead">
    Runs Mihon and CloudStream extensions on this computer, for Yorin here and on your other devices.
  </p>

  {#if v && p}
    <!-- The switch and its status -->
    <section class="card head" class:bad={failed}>
      <div class="top">
        <span class="tile" class:bad={failed} class:on={!failed && !off} aria-hidden="true">
          <Icon name={failed ? 'circle-alert' : 'server'} size={22} stroke={2} />
        </span>
        <div class="who">
          <div class="name">{failed ? 'The Yorin server couldn’t start' : 'Yorin server'}</div>
          <div class="state" class:down={v.phase === 'downloading'}>
            {#if failed}
              {v.reason}
            {:else}
              <span
                class="dot"
                class:run={v.phase === 'running'}
                class:wait={v.phase === 'starting' || v.phase === 'downloading'}
                aria-hidden="true"
              ></span>
              {statusLine(v)}
            {/if}
          </div>
        </div>
        {#if v.phase === 'running'}
          <Button size="sm" onclick={toggleLog} aria-expanded={logOpen}>
            {logOpen ? 'Hide log' : 'Show log'}
          </Button>
        {/if}
        <Toggle
          label="Yorin server"
          checked={p.enabled}
          disabled={busy && v.phase === 'downloading'}
          onchange={(on) => void yorinServer.setEnabled(on)}
        />
      </div>
      {#if v.phase === 'downloading'}
        <div class="progress">
          <ProgressBar value={v.total ? v.downloaded / v.total : 0} label="Downloading the Yorin server" />
        </div>
      {/if}
      {#if failed}
        <div class="actions">
          <Button variant="primary" size="sm" onclick={() => void yorinServer.retry()} loading={busy}>
            Retry
          </Button>
          <Button size="sm" onclick={openPort}>Change port</Button>
          <Button size="sm" onclick={toggleLog} aria-expanded={logOpen}>
            {logOpen ? 'Hide full log' : 'Show full log'}
          </Button>
        </div>
      {/if}
      {#if editPort && (failed || v.phase !== 'off')}
        {@render portEditor()}
      {/if}
    </section>

    {#if yorinServer.error}
      <p class="err" role="alert">{yorinServer.error}</p>
    {/if}

    {#if off}
      <!-- Off: what it is, one download -->
      <section class="card explain">
        <h3>Use extensions Yorin can’t run by itself</h3>
        <p class="body">
          Mihon manga extensions and CloudStream extensions are made for Android. The Yorin server runs them
          on this computer, and Yorin here, on your phone and on your TV uses them like any other source.
        </p>
        <div class="cap">CHOOSE WHAT TO RUN</div>
        <div class="picks" role="group" aria-label="Choose what to run">
          <div class="pick fixed">
            <span class="box on" aria-hidden="true"><Icon name="check" size={13} stroke={3.2} /></span>
            <span class="txt">
              <span class="t">Mihon and Aniyomi extensions</span><span class="s">Manga and anime</span>
            </span>
            <span class="size">included</span>
          </div>
          <label class="pick">
            <input type="checkbox" bind:checked={pickCloudstream} />
            <span class="box" aria-hidden="true"><Icon name="check" size={13} stroke={3.2} /></span>
            <span class="txt">
              <span class="t">CloudStream extensions</span><span class="s">Movies, shows and anime</span>
            </span>
            <span class="size">included</span>
          </label>
          <label class="pick">
            <input type="checkbox" bind:checked={pickMihon} />
            <span class="box" aria-hidden="true"><Icon name="check" size={13} stroke={3.2} /></span>
            <span class="txt">
              <span class="t">Suwayomi (optional)</span><span class="s">
                Manga through Suwayomi-Server too
              </span>
            </span>
            <span class="size">{aboutSize(v.suwayomiBytes) ?? ''}</span>
          </label>
        </div>
        <div class="go">
          <Button variant="primary" onclick={() => void turnOn()} loading={busy}>
            {needsDownload ? `Turn on and download${sizeWords ? ` (${sizeWords})` : ''}` : 'Turn on'}
          </Button>
          <span class="t-footnote t-3">
            {needsDownload ? 'Downloaded once, then it starts with Yorin.' : 'It starts with Yorin.'}
          </span>
        </div>
      </section>
      <p class="note">
        Starts as <b>This computer only</b>. You can share it on your network afterwards. It stops when you
        quit Yorin.
      </p>
    {:else}
      {#if failed && logOpen === false}
        <section class="card">
          <div class="cap">LAST LINES OF THE LOG</div>
          <pre class="log" aria-label="Last lines of the log">{v.log.join('\n')}</pre>
        </section>
      {/if}
      {#if logOpen}
        <section class="card">
          <div class="cap">{failed ? 'LOG' : 'LOG'}</div>
          <pre class="log tall" aria-label="Log">{logLines.join('\n')}</pre>
        </section>
      {/if}

      <!-- Engines -->
      <section class="card">
        <div class="cap">ENGINES</div>
        <ul class="engines">
          {#each v.engines as e (e.id)}
            <li class="engine">
              <span class="letter {e.id}" aria-hidden="true">{e.id === 'mihon' ? 'M' : 'C'}</span>
              <div class="who">
                <div class="name sm">{e.name}</div>
                <div class="state">{e.detail}</div>
              </div>
              <div class="est" class:run={e.status === 'running'} class:bad={e.status === 'failed'}>
                <span
                  class="dot"
                  class:run={e.status === 'running'}
                  class:wait={e.status === 'starting'}
                  class:bad={e.status === 'failed'}
                  aria-hidden="true"
                ></span>
                {engineStatusLabel(e)}
              </div>
              <Toggle
                label={e.name}
                checked={e.enabled}
                disabled={lastEngine(e.id)}
                onchange={(on) => setEngine(e.id, on)}
              />
            </li>
          {/each}
        </ul>
      </section>

      {#if !failed && p.cloudstream}
        <OtherTitles running={v.phase === 'running'} />
      {/if}

      {#if !failed}
        <ServerRepositories running={v.phase === 'running'} />
      {/if}

      {#if !failed}
        <!-- Who can connect -->
        <section class="card connect">
          <div class="cols" class:withqr={!!v.pairing}>
            <div class="left">
              <div class="cap">WHO CAN CONNECT</div>
              <div
                class="radios"
                role="radiogroup"
                aria-label="Who can connect"
                tabindex="-1"
                onkeydown={radioKeys}
              >
                <button
                  type="button"
                  role="radio"
                  aria-checked={p.access === 'local'}
                  tabindex={p.access === 'local' ? 0 : -1}
                  class="opt"
                  class:sel={p.access === 'local'}
                  onclick={() => setAccess('local')}
                >
                  <span class="ring" aria-hidden="true"></span>
                  <span class="txt">
                    <span class="t">This computer only</span><span class="s">
                      Yorin on this computer uses it. Nothing on your network can reach it.
                    </span>
                  </span>
                </button>
                <button
                  type="button"
                  role="radio"
                  aria-checked={p.access === 'network'}
                  tabindex={p.access === 'network' ? 0 : -1}
                  class="opt"
                  class:sel={p.access === 'network'}
                  onclick={() => setAccess('network')}
                >
                  <span class="ring" aria-hidden="true"></span>
                  <span class="txt">
                    <span class="t">Share on my network</span><span class="s">
                      Your phone, tablet and TV on the same Wi-Fi can connect with the access key.
                    </span>
                  </span>
                </button>
              </div>

              {#if p.access === 'network'}
                <div class="addr">
                  <div class="lbl">Address</div>
                  {#if v.pairing}
                    <div class="row">
                      <code>{v.pairing.address}</code>
                      <Button size="sm" onclick={() => void copyAddress(v.pairing!.address)}>Copy</Button>
                    </div>
                    <p class="help">
                      In Yorin on your phone: Settings › Sources › <b>Connect a Yorin server</b>, then pick
                      this computer or scan the code.
                    </p>
                  {:else}
                    <p class="help">
                      {v.phase === 'running'
                        ? 'No network address found. Connect to your Wi-Fi or Ethernet.'
                        : 'The address shows when the server is running.'}
                    </p>
                  {/if}
                </div>
              {/if}

              <div class="actions">
                <Button size="sm" onclick={() => (confirmReset = true)} disabled={v.phase !== 'running'}>
                  Reset access key
                </Button>
                <Button size="sm" onclick={openPort}>Change port</Button>
              </div>
              {#if confirmReset}
                <div class="inline" role="alertdialog" aria-label="Reset the access key">
                  <span class="t-footnote">Devices paired before stop working until they connect again.</span>
                  <Button size="sm" variant="danger" onclick={() => void resetKey()}>Make a new key</Button>
                  <Button size="sm" variant="ghost" onclick={() => (confirmReset = false)}>Cancel</Button>
                </div>
              {/if}
              {#if editPort && !failed}
                {@render portEditor()}
              {/if}
            </div>

            {#if v.pairing}
              <div class="qr">
                <div class="code" role="img" aria-label="QR code with this server's address and access key">
                  <img alt="" src={`data:image/svg+xml;utf8,${encodeURIComponent(v.pairing.qrSvg)}`} />
                </div>
                <div class="key">Access key <b>{v.pairing.accessKey}</b></div>
                <p class="warn">The code contains the access key: only show it to your own devices.</p>
              </div>
            {/if}
          </div>
        </section>
      {:else}
        <p class="note">
          While it is stopped, its sources and add-ons show as Paused. Titles and progress stay in your
          library.
        </p>
      {/if}
    {/if}

    <p class="legal">
      Open source (GPL-3.0). The optional Suwayomi engine runs Suwayomi-Server (MPL-2.0). Not affiliated with
      Suwayomi, Mihon or CloudStream.
    </p>
  {:else}
    <section class="card"><div class="state">Loading…</div></section>
  {/if}
</div>

{#snippet portEditor()}
  <form
    class="inline port"
    onsubmit={(e) => {
      e.preventDefault();
      void savePort();
    }}
  >
    <label class="pf">
      <span class="lbl">Port</span>
      <input
        inputmode="numeric"
        bind:value={portText}
        aria-describedby="ys-port-hint"
        aria-invalid={!portOk}
      />
    </label>
    <Button size="sm" variant="primary" type="submit" disabled={!portOk || busy}>Save</Button>
    <Button size="sm" variant="ghost" onclick={() => (editPort = false)}>Cancel</Button>
    <span id="ys-port-hint" class="t-footnote" class:badhint={!portOk}>{portHint} Restarts the server.</span>
  </form>
{/snippet}

<style>
  .ys {
    --sw-on: var(--color-primary);
    display: flex;
    flex-direction: column;
    gap: 16px;
    max-width: 880px;
  }
  .lead {
    margin: -14px 0 4px;
    font-size: 14px;
    color: var(--color-text-2);
  }
  .card {
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    padding: 20px;
  }
  .head {
    padding: 18px 20px;
  }
  .top {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  .tile {
    display: grid;
    place-items: center;
    flex: none;
    width: 44px;
    height: 44px;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    color: var(--color-primary);
  }
  .tile.on {
    background: var(--color-primary-soft);
  }
  .tile.bad {
    background: color-mix(in srgb, var(--color-danger) 18%, transparent);
    color: var(--color-danger);
  }
  .who {
    flex: 1;
    min-width: 0;
  }
  .name {
    font-size: 15px;
    font-weight: 700;
  }
  .name.sm {
    font-size: 14px;
    font-weight: 600;
  }
  .state {
    display: flex;
    align-items: center;
    gap: 7px;
    margin-top: 2px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .dot {
    flex: none;
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--color-text-3);
  }
  .dot.run {
    background: var(--color-success);
  }
  .dot.wait {
    background: var(--color-warning);
  }
  .dot.bad {
    background: var(--color-danger);
  }
  .progress {
    margin: 14px 0 0 58px;
  }
  .actions {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    margin: 14px 0 0 58px;
  }
  .connect .actions {
    margin-left: 0;
  }
  .cap {
    margin-bottom: 12px;
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.08em;
    color: var(--color-text-2);
  }
  .err {
    margin: -6px 4px 0;
    font-size: 13px;
    color: var(--color-danger);
  }

  /* Engines */
  .engines {
    list-style: none;
    margin: 0;
    padding: 0;
  }
  .engine {
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 11px 0;
  }
  .engine + .engine {
    border-top: 1px solid var(--color-separator);
  }
  .letter {
    display: grid;
    place-items: center;
    flex: none;
    width: 36px;
    height: 36px;
    border-radius: 10px;
    color: #fff;
    font-size: 15px;
    font-weight: 800;
  }
  .letter.mihon {
    background: linear-gradient(135deg, var(--sys-blue), var(--sys-indigo));
  }
  .letter.cloudstream {
    background: linear-gradient(135deg, var(--sys-orange), var(--sys-red));
  }
  .est {
    display: flex;
    align-items: center;
    gap: 7px;
    font-size: 13px;
    color: var(--color-text-2);
  }

  /* Who can connect */
  .cols {
    display: grid;
    gap: 24px;
  }
  .cols.withqr {
    grid-template-columns: 1fr 190px;
  }
  .radios {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .opt {
    display: flex;
    align-items: flex-start;
    gap: 12px;
    width: 100%;
    padding: 12px 14px;
    border: none;
    border-radius: var(--radius-md);
    background: transparent;
    box-shadow: inset 0 0 0 1px var(--color-separator);
    color: inherit;
    font: inherit;
    text-align: left;
    cursor: pointer;
    transition:
      box-shadow var(--dur-fast),
      background var(--dur-fast);
  }
  .opt:hover {
    background: var(--color-hover);
  }
  .opt.sel {
    background: var(--color-primary-soft);
    box-shadow: inset 0 0 0 1.5px var(--color-primary);
  }
  .opt:focus-visible,
  .pick:has(input:focus-visible) .box {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .ring {
    flex: none;
    width: 18px;
    height: 18px;
    margin-top: 1px;
    border-radius: 50%;
    box-shadow: inset 0 0 0 1.5px var(--color-text-3);
  }
  .opt.sel .ring {
    box-shadow:
      inset 0 0 0 5px var(--color-card),
      inset 0 0 0 20px var(--color-primary);
  }
  .txt {
    display: flex;
    flex-direction: column;
    gap: 2px;
    min-width: 0;
  }
  .t {
    font-size: 14px;
    font-weight: 600;
  }
  .s {
    font-size: 13px;
    color: var(--color-text-2);
  }
  .addr {
    margin-top: 18px;
  }
  .lbl {
    margin-bottom: 6px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .row {
    display: flex;
    gap: 8px;
  }
  code {
    flex: 1;
    display: flex;
    align-items: center;
    min-width: 0;
    height: 36px;
    padding: 0 12px;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    font-family: var(--font-mono);
    font-size: 13px;
    font-weight: 600;
    user-select: all;
  }
  .help {
    margin: 10px 0 0;
    font-size: 13px;
    line-height: 1.45;
    color: var(--color-text-2);
  }
  .help b {
    color: var(--color-text);
  }
  .connect .actions {
    margin-top: 16px;
  }
  .inline {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 10px;
    margin-top: 12px;
    padding: 10px 12px;
    border-radius: var(--radius-md);
    background: var(--color-fill);
  }
  .head .inline {
    margin-left: 58px;
  }
  .pf {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .pf input {
    width: 84px;
    height: 32px;
    padding: 0 10px;
    border: none;
    border-radius: var(--radius-xs);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-separator);
    font: inherit;
    color: var(--color-text);
  }
  .pf input[aria-invalid='true'] {
    box-shadow: inset 0 0 0 1.5px var(--color-danger);
  }
  .pf input:focus-visible {
    outline: 2px solid var(--color-focus);
  }
  .badhint {
    color: var(--color-danger);
  }
  .qr {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    padding-top: 28px;
    text-align: center;
  }
  .code {
    width: 170px;
    height: 170px;
    border-radius: var(--radius-sm);
    overflow: hidden;
    background: #fff;
  }
  .code img {
    display: block;
    width: 100%;
    height: 100%;
  }
  .key {
    font-size: 13px;
    color: var(--color-text-2);
  }
  .key b {
    font-family: var(--font-mono);
    color: var(--color-text);
  }
  .warn {
    margin: 0;
    font-size: 12px;
    line-height: 1.4;
    color: var(--color-text-2);
  }

  /* Log */
  .log {
    margin: 0;
    padding: 14px;
    border-radius: var(--radius-md);
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    font-family: var(--font-mono);
    font-size: 12.5px;
    line-height: 1.6;
    overflow: auto;
    white-space: pre;
  }
  .log.tall {
    max-height: 320px;
  }

  /* Off */
  .explain h3 {
    margin: 0 0 8px;
    font-size: 15px;
    font-weight: 700;
  }
  .body {
    margin: 0 0 18px;
    font-size: 14px;
    line-height: 1.5;
    color: var(--color-text-2);
  }
  .picks {
    display: flex;
    flex-direction: column;
  }
  .pick {
    position: relative;
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 11px 0;
    cursor: pointer;
  }
  .pick + .pick {
    border-top: 1px solid var(--color-separator);
  }
  .pick input {
    position: absolute;
    opacity: 0;
    width: 20px;
    height: 20px;
    margin: 0;
  }
  .box {
    display: grid;
    place-items: center;
    flex: none;
    width: 20px;
    height: 20px;
    border-radius: 6px;
    color: transparent;
    box-shadow: inset 0 0 0 1.5px var(--color-text-3);
  }
  .pick input:checked + .box {
    background: var(--color-primary);
    color: var(--color-on-primary);
    box-shadow: none;
  }
  .pick.fixed {
    cursor: default;
  }
  .box.on {
    background: var(--color-primary);
    color: var(--color-on-primary);
    box-shadow: none;
  }
  .pick input:disabled + .box {
    opacity: 0.6;
  }
  .pick .txt {
    flex: 1;
  }
  .size {
    font-size: 13px;
    color: var(--color-text-2);
  }
  .go {
    display: flex;
    align-items: center;
    gap: 14px;
    margin-top: 20px;
  }
  .note {
    margin: 0 4px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .note b {
    color: var(--color-text);
  }
  .legal {
    margin: 0 4px;
    font-size: 12px;
    color: var(--color-text-2);
  }
</style>
