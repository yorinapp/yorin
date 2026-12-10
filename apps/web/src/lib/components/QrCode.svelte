<script lang="ts">
  import { encodeQr, qrPath } from '$lib/qr.ts';

  /** A real QR code for `text`, encoded here (no service, no request) and drawn as one inline SVG path. */
  let { text, label, size = 112 }: { text: string; label: string; size?: number } = $props();

  const art = $derived(qrPath(encodeQr(text), 2));
</script>

<svg
  width={size}
  height={size}
  viewBox={art.viewBox}
  role="img"
  aria-label={label}
  shape-rendering="crispEdges"
>
  <rect width="100%" height="100%" fill="#fff" rx="2" />
  <path d={art.d} fill="#0f1030" />
</svg>

<style>
  svg {
    flex: none;
    border-radius: 10px;
  }
</style>
