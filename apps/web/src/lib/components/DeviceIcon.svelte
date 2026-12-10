<script lang="ts">
  /** Outline icon for a device, from the paths in downloads.ts (24×24, stroke). */
  let { d, size = 22, stroke = 1.9 }: { d: string; size?: number; stroke?: number } = $props();
</script>

<svg
  width={size}
  height={size}
  viewBox="0 0 24 24"
  fill="none"
  stroke="currentColor"
  stroke-width={stroke}
  stroke-linecap="round"
  stroke-linejoin="round"
  aria-hidden="true"
  focusable="false"
>
  <path {d} />
</svg>
