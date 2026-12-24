export type Swatch = { bg: string; fg: string };

const hex = (n: number) => Math.round(n).toString(16).padStart(2, '0');
const luma = (r: number, g: number, b: number) => (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;

/**
 * The colour inside a balloon's box, to cover the original text with, and the ink to letter with. The text's own
 * pixels are the minority, so the lightest (or, in a dark balloon, the darkest) pixels give the background.
 */
export function swatchOf(rgba: Uint8ClampedArray): Swatch {
  const px: [number, number, number, number][] = [];
  for (let i = 0; i + 3 < rgba.length; i += 4)
    px.push([rgba[i]!, rgba[i + 1]!, rgba[i + 2]!, luma(rgba[i]!, rgba[i + 1]!, rgba[i + 2]!)]);
  if (!px.length) return { bg: '#ffffff', fg: '#111111' };
  px.sort((a, b) => a[3] - b[3]);
  const dark = px[Math.floor(px.length / 2)]![3] < 0.4;
  const take = px.slice(
    dark ? 0 : Math.floor(px.length * 0.55),
    dark ? Math.ceil(px.length * 0.45) : px.length,
  );
  const n = Math.max(1, take.length);
  const [r, g, b] = [0, 1, 2].map((k) => take.reduce((s, p) => s + p[k]!, 0) / n) as [number, number, number];
  return { bg: `#${hex(r)}${hex(g)}${hex(b)}`, fg: dark ? '#f5f5f5' : '#111111' };
}

/** Swatches for boxes (fractions of the page) of a decoded page. */
export function swatches(
  bitmap: ImageBitmap,
  boxes: { x: number; y: number; w: number; h: number }[],
): Swatch[] {
  const scale = Math.min(1, 900 / Math.max(bitmap.width, bitmap.height));
  const w = Math.max(1, Math.round(bitmap.width * scale));
  const h = Math.max(1, Math.round(bitmap.height * scale));
  const canvas = new OffscreenCanvas(w, h);
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx) return boxes.map(() => ({ bg: '#ffffff', fg: '#111111' }));
  ctx.drawImage(bitmap, 0, 0, w, h);
  return boxes.map((b) => {
    const x = Math.max(0, Math.floor(b.x * w));
    const y = Math.max(0, Math.floor(b.y * h));
    const bw = Math.max(1, Math.min(w - x, Math.ceil(b.w * w)));
    const bh = Math.max(1, Math.min(h - y, Math.ceil(b.h * h)));
    return swatchOf(ctx.getImageData(x, y, bw, bh).data);
  });
}
