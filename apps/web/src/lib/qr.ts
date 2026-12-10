/**
 * A small QR Code encoder (ISO/IEC 18004), byte mode, error correction level M, versions 1 to 6 (up to 106 bytes).
 * It runs at build time, so the download page ships a real code as inline SVG and asks no service for one.
 */

// [total codewords, EC codewords per block, blocks in group 1, data codewords per group-1 block]; versions 1 to 6, level M.
const M_TABLE: readonly (readonly [number, number, number, number])[] = [
  [26, 10, 1, 16],
  [44, 16, 1, 28],
  [70, 26, 1, 44],
  [100, 18, 2, 32],
  [134, 24, 2, 43],
  [172, 16, 4, 27],
];

const EXP = new Uint8Array(512);
const LOG = new Uint8Array(256);
{
  let x = 1;
  for (let i = 0; i < 255; i++) {
    EXP[i] = x;
    LOG[x] = i;
    x <<= 1;
    if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i++) EXP[i] = EXP[i - 255]!;
}
const gmul = (a: number, b: number) => (a === 0 || b === 0 ? 0 : EXP[LOG[a]! + LOG[b]!]!);

function reedSolomon(data: number[], degree: number): number[] {
  // Generator polynomial: product of (x - α^i).
  let gen = [1];
  for (let i = 0; i < degree; i++) {
    const next = new Array<number>(gen.length + 1).fill(0);
    gen.forEach((c, j) => {
      next[j] = (next[j] ?? 0) ^ gmul(c, EXP[i]!);
      next[j + 1] = (next[j + 1] ?? 0) ^ c;
    });
    gen = next;
  }
  // gen is little-endian (constant term first); divide data by it.
  const rem = new Array<number>(degree).fill(0);
  for (const b of data) {
    const factor = b ^ rem.shift()!;
    rem.push(0);
    for (let i = 0; i < degree; i++) rem[i] = rem[i]! ^ gmul(gen[degree - 1 - i]!, factor);
  }
  return rem;
}

export type QrCode = { size: number; modules: boolean[][]; version: number };

export function encodeQr(text: string): QrCode {
  const bytes = Array.from(new TextEncoder().encode(text));
  let version = 0;
  for (let v = 1; v <= M_TABLE.length; v++) {
    const [total, ec, blocks, per] = M_TABLE[v - 1]!;
    void total;
    void ec;
    if (4 + 8 + bytes.length * 8 <= blocks * per * 8) {
      version = v;
      break;
    }
  }
  if (!version) throw new Error(`QR: ${bytes.length} bytes do not fit versions 1 to ${M_TABLE.length}`);
  const [total, ecLen, nBlocks, perBlock] = M_TABLE[version - 1]!;
  const dataLen = nBlocks * perBlock;
  void total;

  // Bit stream: mode 0100 (bytes), 8-bit count, data, terminator, padding.
  const bits: number[] = [];
  const push = (v: number, n: number) => {
    for (let i = n - 1; i >= 0; i--) bits.push((v >>> i) & 1);
  };
  push(0b0100, 4);
  push(bytes.length, 8);
  bytes.forEach((b) => push(b, 8));
  push(0, Math.min(4, dataLen * 8 - bits.length));
  while (bits.length % 8) bits.push(0);
  const data: number[] = [];
  for (let i = 0; i < bits.length; i += 8) data.push(parseInt(bits.slice(i, i + 8).join(''), 2));
  for (let pad = 0xec; data.length < dataLen; pad ^= 0xec ^ 0x11) data.push(pad);

  // Split into blocks, add error correction, interleave.
  const blocks: number[][] = [];
  for (let i = 0; i < nBlocks; i++) blocks.push(data.slice(i * perBlock, (i + 1) * perBlock));
  const ecs = blocks.map((b) => reedSolomon(b, ecLen));
  const codewords: number[] = [];
  for (let i = 0; i < perBlock; i++) for (const b of blocks) codewords.push(b[i]!);
  for (let i = 0; i < ecLen; i++) for (const e of ecs) codewords.push(e[i]!);

  const size = 17 + 4 * version;
  const mk = () => Array.from({ length: size }, () => new Array<boolean>(size).fill(false));
  const base = mk();
  const isFn = mk();
  const setFn = (x: number, y: number, dark: boolean) => {
    base[y]![x] = dark;
    isFn[y]![x] = true;
  };

  // Timing patterns.
  for (let i = 0; i < size; i++) {
    setFn(6, i, i % 2 === 0);
    setFn(i, 6, i % 2 === 0);
  }
  // Finder patterns with separators.
  const finder = (cx: number, cy: number) => {
    for (let dy = -4; dy <= 4; dy++)
      for (let dx = -4; dx <= 4; dx++) {
        const x = cx + dx;
        const y = cy + dy;
        if (x < 0 || y < 0 || x >= size || y >= size) continue;
        const d = Math.max(Math.abs(dx), Math.abs(dy));
        setFn(x, y, d !== 2 && d !== 4);
      }
  };
  finder(3, 3);
  finder(size - 4, 3);
  finder(3, size - 4);
  // One alignment pattern (versions 2 to 6) at the bottom right.
  if (version >= 2) {
    const c = size - 7;
    for (let dy = -2; dy <= 2; dy++)
      for (let dx = -2; dx <= 2; dx++) setFn(c + dx, c + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
  }

  const formatBits = (mask: number) => {
    const d = mask; // level M = 0b00
    let rem = d;
    for (let i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
    return ((d << 10) | rem) ^ 0x5412;
  };
  const drawFormat = (grid: boolean[][], mask: number) => {
    const bits15 = formatBits(mask);
    const bit = (i: number) => ((bits15 >>> i) & 1) !== 0;
    const set = (x: number, y: number, v: boolean) => {
      grid[y]![x] = v;
    };
    for (let i = 0; i <= 5; i++) set(8, i, bit(i));
    set(8, 7, bit(6));
    set(8, 8, bit(7));
    set(7, 8, bit(8));
    for (let i = 9; i < 15; i++) set(14 - i, 8, bit(i));
    for (let i = 0; i < 8; i++) set(size - 1 - i, 8, bit(i));
    for (let i = 8; i < 15; i++) set(8, size - 15 + i, bit(i));
    set(8, size - 8, true);
  };
  // Reserve the format area so data skips it.
  drawFormat(base, 0);
  for (let i = 0; i <= 8; i++) {
    isFn[8]![i] = true;
    isFn[i]![8] = true;
  }
  for (let i = 0; i < 8; i++) {
    isFn[8]![size - 1 - i] = true;
    isFn[size - 1 - i]![8] = true;
  }
  isFn[size - 8]![8] = true;

  // Data, zigzag from the bottom right.
  const dataGrid = base.map((r) => r.slice());
  let bi = 0;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < size; vert++)
      for (let j = 0; j < 2; j++) {
        const x = right - j;
        const upward = ((right + 1) & 2) === 0;
        const y = upward ? size - 1 - vert : vert;
        if (!isFn[y]![x] && bi < codewords.length * 8) {
          dataGrid[y]![x] = ((codewords[bi >> 3]! >>> (7 - (bi & 7))) & 1) !== 0;
          bi++;
        }
      }
  }

  const maskFn = [
    (x: number, y: number) => (x + y) % 2 === 0,
    (_x: number, y: number) => y % 2 === 0,
    (x: number) => x % 3 === 0,
    (x: number, y: number) => (x + y) % 3 === 0,
    (x: number, y: number) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2 === 0,
    (x: number, y: number) => ((x * y) % 2) + ((x * y) % 3) === 0,
    (x: number, y: number) => (((x * y) % 2) + ((x * y) % 3)) % 2 === 0,
    (x: number, y: number) => (((x + y) % 2) + ((x * y) % 3)) % 2 === 0,
  ];

  let best: boolean[][] | null = null;
  let bestScore = Infinity;
  for (let m = 0; m < 8; m++) {
    const g = dataGrid.map((r) => r.slice());
    for (let y = 0; y < size; y++)
      for (let x = 0; x < size; x++) if (!isFn[y]![x] && maskFn[m]!(x, y)) g[y]![x] = !g[y]![x];
    drawFormat(g, m);
    const s = penalty(g, size);
    if (s < bestScore) {
      bestScore = s;
      best = g;
    }
  }
  return { size, modules: best!, version };
}

function penalty(g: boolean[][], n: number): number {
  let score = 0;
  const lines: boolean[][] = [];
  for (let i = 0; i < n; i++) {
    lines.push(g[i]!);
    lines.push(g.map((r) => r[i]!));
  }
  const pat1 = [true, false, true, true, true, false, true, false, false, false, false];
  const pat2 = [false, false, false, false, true, false, true, true, true, false, true];
  for (const line of lines) {
    let run = 1;
    for (let i = 1; i <= n; i++) {
      if (i < n && line[i] === line[i - 1]) run++;
      else {
        if (run >= 5) score += 3 + (run - 5);
        run = 1;
      }
    }
    for (let i = 0; i + 11 <= n; i++) {
      if (pat1.every((v, k) => line[i + k] === v) || pat2.every((v, k) => line[i + k] === v)) score += 40;
    }
  }
  for (let y = 0; y < n - 1; y++)
    for (let x = 0; x < n - 1; x++) {
      const v = g[y]![x];
      if (v === g[y]![x + 1] && v === g[y + 1]![x] && v === g[y + 1]![x + 1]) score += 3;
    }
  let dark = 0;
  for (const r of g) for (const v of r) if (v) dark++;
  score += Math.floor(Math.abs((dark * 20) / (n * n) - 10)) * 10;
  return score;
}

/** One SVG path (`M x y h1 v1 h-1 z` per dark module) for a code with a quiet-zone border of `border` modules. */
export function qrPath(code: QrCode, border = 2): { d: string; viewBox: string } {
  let d = '';
  code.modules.forEach((row, y) =>
    row.forEach((on, x) => {
      if (on) d += `M${x + border} ${y + border}h1v1h-1z`;
    }),
  );
  const s = code.size + border * 2;
  return { d, viewBox: `0 0 ${s} ${s}` };
}
