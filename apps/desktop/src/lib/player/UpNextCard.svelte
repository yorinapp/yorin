<script lang="ts">
  import Play from '@lucide/svelte/icons/play';

  /**
   * "Up next" during the credits (pp-upnext): the next episode's still (or a tinted tile with its number), the
   * countdown, Play now and Watch credits (which cancels the countdown).
   */
  let {
    label,
    tag,
    imageUrl = null,
    seconds,
    onplay,
    oncancel,
  }: {
    label: string;
    /** "E3". */
    tag: string;
    imageUrl?: string | null;
    seconds: number;
    onplay: () => void;
    oncancel: () => void;
  } = $props();

  let broken = $state(false);
</script>

<section class="upnext" aria-label="Up next">
  <div class="still">
    {#if imageUrl && !broken}<img src={imageUrl} alt="" onerror={() => (broken = true)} />{/if}
    <span class="tag">{tag}</span>
  </div>
  <div class="text">
    <span class="lbl" role="timer" aria-live="off">Up next in {seconds}</span>
    <strong>{label}</strong>
    <div class="row">
      <button class="btn primary" onclick={onplay}>
        <Play size={12} fill="currentColor" strokeWidth={0} /> Play now
      </button>
      <button class="btn" onclick={oncancel}>Watch credits</button>
    </div>
  </div>
</section>

<style>
  .upnext {
    position: absolute;
    right: calc(var(--panel-space, 0px) + 28px);
    bottom: 110px;
    z-index: 3;
    display: flex;
    gap: 14px;
    align-items: center;
    padding: 14px;
    border-radius: 16px;
    background: rgb(24 24 28 / 0.92);
    border: 1px solid rgb(255 255 255 / 0.1);
    color: #fff;
    box-shadow: 0 10px 30px rgb(0 0 0 / 0.4);
  }
  .still {
    position: relative;
    flex: none;
    width: 136px;
    height: 84px;
    border-radius: 8px;
    overflow: hidden;
    background: linear-gradient(
      160deg,
      color-mix(in srgb, var(--mode-accent, #0a84ff) 38%, #1d2129),
      #1d2129
    );
  }
  .still img {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    object-fit: cover;
  }
  .tag {
    position: absolute;
    left: 8px;
    top: 6px;
    font: 700 13px/1 var(--font-sans);
    text-shadow: 0 1px 3px #000;
  }
  .text {
    display: grid;
    gap: 5px;
  }
  .lbl {
    font: 700 12px/1 var(--font-sans);
    letter-spacing: 0.06em;
    text-transform: uppercase;
    font-variant-numeric: tabular-nums;
    color: color-mix(in srgb, var(--mode-accent, #0a84ff) 70%, #fff);
  }
  strong {
    font: 650 15px/1.3 var(--font-sans);
  }
  .row {
    display: flex;
    gap: 8px;
    margin-top: 4px;
  }
  .btn {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    height: 32px;
    padding: 0 14px;
    border-radius: 8px;
    border: 0;
    background: rgb(255 255 255 / 0.14);
    color: #fff;
    font: 600 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .btn:hover {
    background: rgb(255 255 255 / 0.22);
  }
  .btn.primary {
    background: var(--mode-accent, #0a84ff);
    color: var(--mode-on, #fff);
  }
  .btn.primary:hover {
    background: color-mix(in srgb, var(--mode-accent, #0a84ff) 85%, #fff);
  }
  .btn:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 2px;
  }
</style>
