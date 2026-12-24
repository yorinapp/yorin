/**
 * Synthetic manga pages for the lettering checks (the dev page `/dev/lettering`, browser mock only). The iOS
 * `TranslationDebugSeed.captions()` page: narration on screentone and free text, with the OCR boxes known.
 */

export type SeedLine = { x: number; y: number; w: number; h: number; text: string };

export type SeedPage = {
  width: number;
  height: number;
  canvas: HTMLCanvasElement;
  url: string;
  lines: SeedLine[];
  /** The blocks as the core's distance grouping makes them: a caption split in pieces. */
  coreBlocks: number[][];
  /** The blocks after the lines of one caption are joined again (lettering item 18). */
  mergedBlocks: number[][];
  translations: Record<string, string>;
};

const FACE = '"Chalkboard SE", "Comic Sans MS", "Comic Neue", sans-serif';

/** Black dots on a staggered grid; `radius` maps 0 (top) to 1 (bottom) to the dot radius. */
function halftone(c: CanvasRenderingContext2D, r: SeedLine, radius: (t: number) => number) {
  c.save();
  c.beginPath();
  c.rect(r.x, r.y, r.w, r.h);
  c.clip();
  c.fillStyle = '#fff';
  c.fillRect(r.x, r.y, r.w, r.h);
  c.fillStyle = '#000';
  const step = 5;
  let row = 0;
  for (let y = r.y; y < r.y + r.h + step; y += step, row++) {
    const rad = radius((y - r.y) / r.h);
    for (let x = r.x + (row % 2 ? step / 2 : 0); x < r.x + r.w + step; x += step) {
      c.beginPath();
      c.arc(x, y, rad, 0, Math.PI * 2);
      c.fill();
    }
  }
  c.restore();
}

/** Lines of text centred on `cx`, `pitch` apart from `top`: draws them (black, white outline) and returns their boxes. */
function lettered(
  c: CanvasRenderingContext2D,
  lines: string[],
  cx: number,
  top: number,
  size: number,
  pitch: number,
  outline: boolean,
): SeedLine[] {
  c.font = `bold ${size}px ${FACE}`;
  c.textAlign = 'center';
  c.textBaseline = 'alphabetic';
  return lines.map((text, k) => {
    const y = top + k * pitch;
    const w = c.measureText(text).width;
    if (outline) {
      c.lineJoin = 'round';
      c.lineWidth = size * 0.22;
      c.strokeStyle = '#fff';
      c.strokeText(text, cx, y + size * 0.8);
    }
    c.fillStyle = '#000';
    c.fillText(text, cx, y + size * 0.8);
    return { x: cx - w / 2, y, w, h: size, text };
  });
}

/** Two halftone caption boxes (the first with a short "…" last line, the second darkening downwards) and free text. */
export async function captionsPage(): Promise<SeedPage> {
  const width = 800;
  const height = 1200;
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const c = canvas.getContext('2d')!;
  await document.fonts?.ready;
  c.fillStyle = '#fff';
  c.fillRect(0, 0, width, height);
  c.strokeStyle = '#000';
  c.lineWidth = 6;
  c.strokeRect(20, 20, 760, 560);
  c.strokeRect(20, 600, 760, 580);
  c.fillStyle = '#1f1f1f';
  c.beginPath();
  c.moveTo(60, 1180);
  c.lineTo(260, 1060);
  c.lineTo(520, 1100);
  c.lineTo(640, 1180);
  c.closePath();
  c.fill();
  halftone(c, { x: 480, y: 120, w: 250, h: 330, text: '' }, () => 1.9);
  halftone(c, { x: 110, y: 700, w: 330, h: 400, text: '' }, (t) => 1.4 + 1.3 * t);
  const lines: SeedLine[] = [
    ...lettered(c, ['My', 'room from', 'a couple', 'years ago'], 605, 150, 30, 34, true),
    ...lettered(c, ['…'], 605, 296, 10, 10, true).map((l) => ({ ...l, w: 24 })),
    ...lettered(
      c,
      ['It wasn’t that', 'long ago, not', 'enough to make', 'me forget the', 'days I spent here.'],
      275,
      790,
      30,
      36,
      true,
    ),
    ...lettered(c, ['I’m back in', 'this town.'], 250, 272, 28, 36, false),
  ];
  return {
    width,
    height,
    canvas,
    url: canvas.toDataURL('image/png'),
    lines,
    coreBlocks: [[0, 1], [2, 3], [4], [5, 6], [7, 8], [9], [10, 11]],
    mergedBlocks: [
      [0, 1, 2, 3, 4],
      [5, 6, 7, 8, 9],
      [10, 11],
    ],
    translations: {
      'My room from a couple years ago …': 'Moja soba pre nekoliko godina …',
      'It wasn’t that long ago, not enough to make me forget the days I spent here.':
        'Nije prošlo toliko dugo, ne dovoljno da zaboravim dane provedene ovde.',
      'I’m back in this town.': 'Vratio sam se u ovaj grad.',
    },
  };
}

/**
 * The first lettering test page: a pink balloon, a gradient narration box, big outlined text on art, a white balloon over
 * hatching, two joined lobes (the "twins") and text straight on art. Each balloon is one block.
 */
export function oldPage(): SeedPage {
  const width = 800;
  const height = 1400;
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const g = canvas.getContext('2d')!;
  const bg = g.createLinearGradient(0, 0, 0, height);
  bg.addColorStop(0, '#6aa0d8');
  bg.addColorStop(1, '#a58fd0');
  g.fillStyle = bg;
  g.fillRect(0, 0, width, height);
  const lines: SeedLine[] = [];
  const blocks: number[][] = [];
  const text = (
    txts: string[],
    cx: number,
    y0: number,
    size: number,
    font: string,
    fill: string,
    stroke?: string,
  ) => {
    g.font = `${size}px ${font}`;
    g.textAlign = 'center';
    g.textBaseline = 'alphabetic';
    const ids: number[] = [];
    txts.forEach((t, i) => {
      const y = y0 + i * size * 1.25;
      const w = g.measureText(t).width;
      if (stroke) {
        g.lineWidth = size * 0.16;
        g.strokeStyle = stroke;
        g.lineJoin = 'round';
        g.strokeText(t, cx, y);
      }
      g.fillStyle = fill;
      g.fillText(t, cx, y);
      ids.push(lines.length);
      lines.push({ x: cx - w / 2, y: y - size * 0.8, w, h: size * 0.95, text: t });
    });
    blocks.push(ids);
  };
  const ellipse = (cx: number, cy: number, rx: number, ry: number, fill?: string) => {
    g.beginPath();
    g.ellipse(cx, cy, rx, ry, 0, 0, 7);
    if (fill) {
      g.fillStyle = fill;
      g.fill();
    }
  };
  const comic = 'Comic Sans MS, sans-serif';
  ellipse(250, 220, 190, 110, '#e8b3c4');
  ellipse(250, 220, 182, 102, '#fbd2dc');
  text(['I never said', 'I was afraid.'], 250, 215, 34, comic, '#7a1020');
  const gb = g.createLinearGradient(0, 400, 0, 560);
  gb.addColorStop(0, '#1b2a5a');
  gb.addColorStop(1, '#5a2e7a');
  g.fillStyle = gb;
  g.fillRect(420, 400, 340, 160);
  g.strokeStyle = '#0a0a20';
  g.lineWidth = 4;
  g.strokeRect(420, 400, 340, 160);
  text(['Three years later,', 'the tide returned.'], 590, 470, 32, 'Georgia, serif', '#ffffff');
  text(['WAIT!'], 300, 760, 130, 'Impact, Arial Black, sans-serif', '#ffffff', '#101010');
  g.fillStyle = '#7d8bb0';
  g.fillRect(60, 900, 680, 300);
  g.strokeStyle = '#2b3350';
  g.lineWidth = 3;
  for (let i = -300; i < 700; i += 14) {
    g.beginPath();
    g.moveTo(60 + i, 1200);
    g.lineTo(60 + i + 300, 900);
    g.stroke();
  }
  ellipse(400, 1050, 210, 90, '#ffffff');
  g.strokeStyle = '#000';
  g.lineWidth = 3;
  g.stroke();
  text(['Then we go down', 'to the pier.'], 400, 1045, 32, comic, '#111');
  g.lineWidth = 6;
  g.strokeStyle = '#000';
  ellipse(150, 420, 95, 70);
  g.stroke();
  ellipse(250, 500, 95, 70);
  g.stroke();
  ellipse(150, 420, 95, 70, '#fff');
  ellipse(250, 500, 95, 70, '#fff');
  text(['Hold on,', 'one second.'], 135, 415, 22, comic, '#111');
  text(['Are you', 'sure?'], 265, 495, 22, comic, '#111');
  text(['Where are you going?'], 400, 1300, 34, 'Arial, sans-serif', '#ffffff', '#1a1a3a');
  return {
    width,
    height,
    canvas,
    url: canvas.toDataURL('image/png'),
    lines,
    coreBlocks: blocks,
    mergedBlocks: blocks,
    translations: {
      'I never said I was afraid.': 'Nikad nisam rekao da me je strah.',
      'Three years later, the tide returned.': 'Tri godine kasnije, plima se vratila.',
      'WAIT!': 'CEKAJ!',
      'Then we go down to the pier.': 'Onda idemo dole do mola.',
      'Hold on, one second.': 'Sacekaj, jos sekund.',
      'Are you sure?': 'Jesi li siguran?',
      'Where are you going?': 'Kuda ides?',
    },
  };
}
