<script lang="ts">
  import { api } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { stremioImportApi } from './index';
  import { number } from './format';
  import { stremioImport } from './store.svelte';

  /**
   * "Import from Stremio" (`docs/stremio-import.md`, board `si-Desktop`): the link code with a QR code, a preview
   * of what Stremio has with a switch each for Library, Watch progress and Add-ons, the import's progress and the
   * result with "Show skipped". The core runs the flow; this only shows it. Keyboard first: the primary button has
   * focus, Enter does what it says, Esc closes (an import keeps going in the background).
   */
  let { open = $bindable(false) }: { open?: boolean } = $props();

  const snap = $derived(stremioImport.snap);
  const phase = $derived(snap?.phase ?? 'idle');

  let library = $state(true);
  let progress = $state(true);
  let addons = $state(true);
  let showSkipped = $state(false);

  // A new preview starts with every switch on.
  $effect(() => {
    if (phase === 'preview') {
      library = true;
      progress = true;
      addons = true;
    }
    if (phase !== 'finished') showSkipped = false;
  });

  // The core went back to idle (cancelled, disconnected): nothing left to show.
  $effect(() => {
    if (open && snap && phase === 'idle') open = false;
  });

  // Steps: Code, Preview, Result.
  const step = $derived(phase === 'linking' ? 0 : phase === 'importing' || phase === 'finished' ? 2 : 1);
  const steps = ['Code', 'Preview', 'Result'];

  const subtitle = $derived(
    phase === 'linking'
      ? 'Sign in on stremio.com to link this app.'
      : phase === 'loading'
        ? 'Reading your Stremio library…'
        : snap?.preview.email || snap?.account.email
          ? `Signed in as ${snap?.preview.email || snap?.account.email}`
          : 'Signed in',
  );

  const anything = $derived(library || progress || addons);
  const skipped = $derived(snap?.result.skippedTitles ?? []);
  const result = $derived(snap?.result);

  function close() {
    open = false;
    void stremioImportApi.close();
  }

  function start() {
    if (!anything) return;
    void stremioImportApi.start({ library, progress, addons });
  }

  function enter(e: KeyboardEvent) {
    // A focused button does what it says; Enter anywhere else does the step's main thing.
    if (e.key !== 'Enter' || e.target instanceof HTMLButtonElement || e.isComposing) return;
    e.preventDefault();
    if (phase === 'preview') start();
    else if (phase === 'linking' && snap?.link) void api.openExternal(snap.link);
    else if (phase === 'finished') close();
  }
</script>

<Sheet bind:open label="Import from Stremio" width={520} onclose={() => void stremioImportApi.close()}>
  <!-- svelte-ignore a11y_no_static_element_interactions -->
  <div class="dlg" onkeydown={enter}>
    <header>
      <h2 class="t-title3">Import from Stremio</h2>
      <p class="sub">{subtitle}</p>
      <ol class="steps" aria-label="Steps">
        {#each steps as name, i (name)}
          <li class:now={i === step} class:done={i < step || (phase === 'finished' && i === 2)}>
            <span class="dot" aria-hidden="true">
              {#if i < step || (phase === 'finished' && i === 2)}<Icon
                  name="check"
                  size={12}
                  stroke={3}
                />{:else}{i + 1}{/if}
            </span>
            <span class="name">{name}</span>
            {#if i < steps.length - 1}<span class="rule" aria-hidden="true"></span>{/if}
          </li>
        {/each}
      </ol>
    </header>

    {#if phase === 'linking' && snap}
      <section class="link" aria-label="Sign in on stremio.com">
        <div class="left">
          <p class="lead">
            Go to <strong>link.stremio.com</strong>, sign in and enter this code. Yorin carries on by itself.
          </p>
          <div class="code" role="img" aria-label="Code {(snap.code ?? '').split('').join(' ')}">
            {#each (snap.code ?? '').split('') as ch, i (i)}<span>{ch}</span>{/each}
          </div>
          <Button
            variant="mode"
            icon="external"
            data-autofocus
            onclick={() => snap?.link && void api.openExternal(snap.link)}
          >
            Open stremio.com
          </Button>
        </div>
        {#if snap.qrSvg}
          <figure class="qr">
            <!-- eslint-disable-next-line svelte/no-at-html-tags -- our own SVG from the core (qrcode), no user input -->
            <div class="svg" aria-label="QR code for the same page">{@html snap.qrSvg}</div>
            <figcaption>Or scan it with another device</figcaption>
          </figure>
        {/if}
      </section>
      <p class="wait">
        <span class="spinner" aria-hidden="true"></span>Waiting for Stremio… The code works for 10 minutes.
      </p>
      <div class="actions">
        <Button variant="secondary" onclick={close}>Cancel</Button>
      </div>
      <p class="fine">Your password stays on stremio.com. Not affiliated with Stremio.</p>
    {:else if phase === 'loading'}
      <p class="busy"><span class="spinner" aria-hidden="true"></span>Reading your Stremio library…</p>
      <div class="actions"><Button variant="secondary" onclick={close}>Cancel</Button></div>
    {:else if phase === 'preview' && snap}
      {@const p = snap.preview}
      <div class="tiles">
        <div class="tile"><strong>{number(p.movies)}</strong><span>Movies</span></div>
        <div class="tile"><strong>{number(p.shows)}</strong><span>Shows</span></div>
        <div class="tile"><strong>{number(p.anime)}</strong><span>Anime</span></div>
      </div>
      <dl class="stats">
        <div>
          <dt>In progress</dt>
          <dd>{number(p.inProgress)}</dd>
        </div>
        <div>
          <dt>Episodes watched</dt>
          <dd>{number(p.episodesWatched)}</dd>
        </div>
        <div>
          <dt>Can’t be placed (unknown id)</dt>
          <dd>{number(p.cantPlace)}</dd>
        </div>
      </dl>
      <div class="switches">
        <div class="sw">
          <div class="txt">
            <div class="ttl">Library</div>
            <div class="det">{number(p.libraryCount)} titles saved in Stremio</div>
          </div>
          <Toggle label="Library" bind:checked={library} />
        </div>
        <div class="sw">
          <div class="txt">
            <div class="ttl">Watch progress</div>
            <div class="det">Watched episodes and resume points, Continue watching too</div>
          </div>
          <Toggle label="Watch progress" bind:checked={progress} />
        </div>
        <div class="sw">
          <div class="txt">
            <div class="ttl">Add-ons ({number(p.addons)})</div>
            <div class="det">Cinemeta and add-ons you already have are skipped</div>
          </div>
          <Toggle label="Add-ons ({number(p.addons)})" bind:checked={addons} />
        </div>
      </div>
      <p class="note">Nothing in your library is removed or marked unwatched.</p>
      <div class="actions">
        <Button variant="secondary" onclick={close}>Cancel</Button>
        <Button variant="mode" disabled={!anything} data-autofocus onclick={start}>Import</Button>
      </div>
    {:else if phase === 'importing' && snap}
      <div class="run">
        <p class="busy">
          <span class="spinner" aria-hidden="true"></span>Importing {number(
            Math.min(snap.done + 1, snap.total),
          )} of {number(snap.total)}
        </p>
        <ProgressBar value={snap.total ? snap.done / snap.total : 0} label="Import progress" height={6} />
        <p class="cur">{snap.current || ' '}</p>
        <p class="fine left-align">It keeps going while you use the app.</p>
      </div>
      <div class="actions">
        <Button variant="ghost" onclick={() => void stremioImportApi.cancel()}>Stop</Button>
        <Button variant="secondary" data-autofocus onclick={close}>Close</Button>
      </div>
    {:else if phase === 'finished' && result}
      <div class="done">
        <span class="tick" aria-hidden="true"><Icon name="check" size={20} stroke={3} /></span>
        <div>
          <h3 class="t-headline">Imported from Stremio</h3>
          <p class="sub">Your titles, watched episodes and resume points are in your library.</p>
        </div>
      </div>
      <dl class="stats card">
        <div>
          <dt>Added to library</dt>
          <dd>{number(result.added)}</dd>
        </div>
        <div>
          <dt>Already in library<small>Kept where they were, progress merged</small></dt>
          <dd>{number(result.alreadyThere)}</dd>
        </div>
        <div>
          <dt>Episodes marked watched</dt>
          <dd>{number(result.episodesWatched)}</dd>
        </div>
        <div>
          <dt>Resume points</dt>
          <dd>{number(result.resumePoints)}</dd>
        </div>
        <div>
          <dt>
            Add-ons added{#if result.addonsSkipped}<small>
                {result.addonsSkipped} skipped: Cinemeta and ones you have
              </small>{/if}
          </dt>
          <dd>{number(result.addonsAdded)}</dd>
        </div>
      </dl>
      {#if skipped.length}
        <div class="skipped">
          <div class="sk-head">
            <div>
              <div class="ttl">
                {number(skipped.length)}
                {skipped.length === 1 ? 'title' : 'titles'} couldn’t be placed
              </div>
              <div class="det">Their ids aren’t ones Yorin knows</div>
            </div>
            <Button
              size="sm"
              variant="secondary"
              aria-expanded={showSkipped}
              onclick={() => (showSkipped = !showSkipped)}
            >
              {showSkipped ? 'Hide skipped' : 'Show skipped'}
            </Button>
          </div>
          {#if showSkipped}
            <ul class="sk-list" aria-label="Skipped titles">
              {#each skipped as t, i (i)}<li>{t}</li>{/each}
            </ul>
          {/if}
        </div>
      {/if}
      <p class="note">Import again later brings only what changed in Stremio since today.</p>
      <div class="actions"><Button variant="mode" data-autofocus onclick={close}>Done</Button></div>
    {:else if phase === 'failed' && snap}
      <div class="fail">
        <Icon name="alert" size={26} />
        <p>{snap.error}</p>
      </div>
      <div class="actions">
        <Button variant="secondary" onclick={close}>Cancel</Button>
        <Button variant="mode" data-autofocus onclick={() => void stremioImportApi.retry()}>
          {snap.signInAgain ? 'Sign in again' : 'Try again'}
        </Button>
      </div>
    {/if}
  </div>
</Sheet>

<style>
  .dlg {
    display: flex;
    flex-direction: column;
    gap: 12px;
    min-width: 0;
  }
  h2 {
    margin: 0;
    font-weight: 800;
  }
  h3 {
    margin: 0;
  }
  .sub {
    margin: 4px 0 0;
    font-size: 13.5px;
    color: var(--color-text-2);
  }
  .steps {
    display: flex;
    align-items: center;
    gap: 10px;
    list-style: none;
    margin: 14px 0 0;
    padding: 0;
  }
  .steps li {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 12.5px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .steps li.now {
    color: var(--color-text);
  }
  .dot {
    display: grid;
    place-items: center;
    width: 20px;
    height: 20px;
    border-radius: 50%;
    font-size: 11px;
    font-weight: 800;
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .now .dot {
    background: var(--mode-accent, var(--color-primary));
    color: var(--color-on-primary, #1e1c3a);
    box-shadow: none;
  }
  .rule {
    width: 18px;
    height: 1px;
    margin-left: 4px;
    background: var(--color-text-3, var(--color-separator));
  }
  .tiles {
    display: flex;
    gap: 10px;
    margin-top: 4px;
  }
  .tile {
    flex: 1;
    display: flex;
    flex-direction: column;
    gap: 2px;
    padding: 12px 14px;
    border-radius: var(--radius-md);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .tile strong {
    font-size: 22px;
    font-weight: 800;
    font-variant-numeric: tabular-nums;
  }
  .tile span {
    font-size: 12.5px;
    color: var(--color-text-2);
  }
  .stats {
    margin: 0;
  }
  .stats > div {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 12px;
    padding: 9px 0;
    font-size: 14px;
  }
  .stats > div + div {
    border-top: 1px solid var(--color-separator);
  }
  .stats dt {
    display: flex;
    flex-direction: column;
  }
  .stats dt small {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .stats dd {
    margin: 0;
    color: var(--color-text-2);
    font-variant-numeric: tabular-nums;
  }
  .stats.card {
    padding: 2px 14px;
    border-radius: var(--radius-md);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .switches {
    padding: 2px 14px;
    border-radius: var(--radius-md);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    --sw-on: var(--mode-accent, var(--color-primary));
  }
  .sw {
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 10px 0;
  }
  .sw + .sw {
    border-top: 1px solid var(--color-separator);
  }
  .txt {
    flex: 1;
    min-width: 0;
  }
  .ttl {
    font-size: 14.5px;
    font-weight: 600;
  }
  .det {
    margin-top: 2px;
    font-size: 12.5px;
    color: var(--color-text-2);
  }
  .note,
  .fine {
    margin: 0;
    font-size: 12.5px;
    color: var(--color-text-2);
  }
  .fine {
    text-align: center;
  }
  .fine.left-align {
    text-align: left;
  }
  .actions {
    display: flex;
    justify-content: flex-end;
    gap: 10px;
    margin-top: 6px;
  }
  .link {
    display: flex;
    gap: 20px;
    align-items: flex-start;
  }
  .left {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 14px;
  }
  .lead {
    margin: 0;
    font-size: 14px;
    line-height: 1.45;
  }
  .code {
    display: flex;
    gap: 8px;
  }
  .code span {
    display: grid;
    place-items: center;
    width: 46px;
    height: 56px;
    border-radius: var(--radius-md);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    font-size: 28px;
    font-weight: 800;
    font-variant-numeric: tabular-nums;
  }
  .qr {
    margin: 0;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    width: 148px;
    flex: none;
  }
  .svg {
    width: 148px;
    height: 148px;
    border-radius: var(--radius-md);
    overflow: hidden;
    background: #fff;
  }
  .svg :global(svg) {
    display: block;
    width: 100%;
    height: 100%;
  }
  .qr figcaption {
    font-size: 11.5px;
    text-align: center;
    color: var(--color-text-2);
  }
  .wait,
  .busy {
    display: flex;
    align-items: center;
    gap: 10px;
    margin: 0;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .busy {
    font-size: 14px;
    color: var(--color-text);
  }
  .spinner {
    flex: none;
    width: 14px;
    height: 14px;
    border-radius: 50%;
    border: 2px solid var(--color-fill-2);
    border-top-color: var(--mode-accent, var(--color-primary));
    animation: spin 0.8s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .spinner {
      animation-duration: 2.4s;
    }
  }
  .run {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .cur {
    margin: 0;
    min-height: 18px;
    font-size: 13px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .done {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  .tick {
    display: grid;
    place-items: center;
    flex: none;
    width: 40px;
    height: 40px;
    border-radius: 50%;
    background: color-mix(in srgb, var(--mode-accent, var(--color-primary)) 18%, transparent);
    color: var(--mode-accent, var(--color-primary));
  }
  .skipped {
    padding: 10px 14px;
    border-radius: var(--radius-md);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .sk-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
  }
  .sk-list {
    list-style: none;
    margin: 10px 0 0;
    padding: 0;
    max-height: 150px;
    overflow: auto;
    font-size: 13px;
  }
  .sk-list li {
    padding: 6px 0;
    border-top: 1px solid var(--color-separator);
  }
  .fail {
    display: flex;
    align-items: center;
    gap: 12px;
    color: var(--color-text);
  }
  .fail p {
    margin: 0;
    font-size: 14px;
  }
</style>
