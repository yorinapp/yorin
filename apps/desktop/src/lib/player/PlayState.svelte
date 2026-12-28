<script lang="ts">
  import CircleAlert from '@lucide/svelte/icons/circle-alert';

  /**
   * The screens for starting a source and for a source that could not play (pp-loading, pp-error): the title's
   * backdrop blurred and dimmed, "Connecting to <provider>" with its quality and place in the list, or "Couldn't play
   * this" with the reason; then Try the next source, Choose a source and (on error) Copy details.
   */
  let {
    kind,
    backdropUrl = null,
    provider = '',
    detail = '',
    reason = '',
    canNext = false,
    onnext,
    onchoose,
    oncopy,
  }: {
    kind: 'loading' | 'error';
    backdropUrl?: string | null;
    provider?: string;
    /** "1080p WEB · source 2 of 4". */
    detail?: string;
    reason?: string;
    canNext?: boolean;
    onnext?: () => void;
    onchoose?: () => void;
    oncopy?: () => void;
  } = $props();

  let copied = $state(false);
  function copy() {
    oncopy?.();
    copied = true;
    setTimeout(() => (copied = false), 2000);
  }
</script>

<div class="state" role={kind === 'error' ? 'alert' : 'status'}>
  {#if backdropUrl}<img class="backdrop" src={backdropUrl} alt="" />{/if}
  <div class="veil"></div>
  <div class="card">
    {#if kind === 'loading'}
      <span class="spinner" aria-hidden="true"></span>
      <h2>{provider ? `Connecting to ${provider}` : 'Connecting'}</h2>
      {#if detail}<p>{detail}</p>{/if}
    {:else}
      <span class="icon" aria-hidden="true"><CircleAlert size={26} strokeWidth={2} /></span>
      <h2>Couldn't play this</h2>
      {#if reason}<p class="reason">{reason}</p>{/if}
    {/if}
    <div class="buttons">
      {#if canNext && onnext}
        <button class="btn" class:primary={kind === 'error'} onclick={onnext}>Try the next source</button>
      {/if}
      {#if onchoose}<button class="btn" onclick={onchoose}>Choose a source</button>{/if}
    </div>
    {#if kind === 'error' && oncopy}
      <button class="copy" onclick={copy}>{copied ? 'Copied' : 'Copy details'}</button>
    {/if}
  </div>
</div>

<style>
  .state {
    position: absolute;
    inset: 0;
    z-index: 2;
    display: grid;
    place-items: center;
    overflow: hidden;
    background: #07080c;
    color: #fff;
  }
  .backdrop {
    position: absolute;
    inset: -48px;
    width: calc(100% + 96px);
    height: calc(100% + 96px);
    object-fit: cover;
    filter: blur(40px) saturate(1.15) brightness(0.42);
  }
  .veil {
    position: absolute;
    inset: 0;
    background:
      radial-gradient(
        ellipse at 70% 40%,
        color-mix(in srgb, var(--mode-accent, #0a84ff) 14%, transparent),
        transparent 60%
      ),
      linear-gradient(to bottom, rgb(7 8 12 / 0.2), rgb(7 8 12 / 0.92) 70%);
  }
  .card {
    position: relative;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    max-width: 480px;
    padding: 0 24px;
    text-align: center;
  }
  h2 {
    margin: 6px 0 0;
    font: 650 22px/1.2 var(--font-sans);
  }
  p {
    margin: 0;
    font: 500 15px/1.4 var(--font-sans);
    color: rgb(235 235 245 / 0.7);
  }
  .reason {
    max-width: 460px;
    overflow-wrap: anywhere;
  }
  .spinner {
    width: 40px;
    height: 40px;
    border-radius: 50%;
    border: 3px solid rgb(255 255 255 / 0.2);
    border-top-color: rgb(255 255 255 / 0.85);
    animation: spin 0.9s linear infinite;
  }
  .icon {
    display: grid;
    place-items: center;
    width: 56px;
    height: 56px;
    border-radius: 50%;
    background: rgb(255 255 255 / 0.12);
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .buttons {
    display: flex;
    gap: 10px;
    margin-top: 14px;
  }
  .btn {
    height: 40px;
    padding: 0 18px;
    border-radius: 12px;
    border: 1px solid rgb(255 255 255 / 0.08);
    background: rgb(40 36 36 / 0.82);
    color: #fff;
    font: 600 14px/1 var(--font-sans);
    cursor: pointer;
  }
  .btn:hover {
    background: rgb(70 64 64 / 0.9);
  }
  .btn.primary {
    border-color: transparent;
    background: var(--mode-accent, #0a84ff);
    color: var(--mode-on, #fff);
  }
  .btn.primary:hover {
    background: color-mix(in srgb, var(--mode-accent, #0a84ff) 85%, #fff);
  }
  .btn:focus-visible,
  .copy:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 2px;
  }
  .copy {
    margin-top: 4px;
    padding: 6px 10px;
    border: 0;
    border-radius: 8px;
    background: transparent;
    color: rgb(235 235 245 / 0.75);
    font: 600 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .copy:hover {
    color: #fff;
  }
  @media (prefers-reduced-motion: reduce) {
    .spinner {
      animation-duration: 3s;
    }
  }
</style>
