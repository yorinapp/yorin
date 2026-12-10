/**
 * A small invented PDF for the browser mock (`mock.ts`): six pages of text, built here so nothing ships as a file.
 * Only used when running without Tauri (`just desktop-web`).
 */
const LINES = [
  'Salt crystallises first at the edges of the pan,',
  'where the brine is shallowest and the sun is kind.',
  'Notes on the third week: the rakes, the rain, the ledger.',
  'Draw the brine, wait for the crust, rake, repeat.',
  'Every page of this sample is invented for Yorin.',
  'The end of the field notes.',
];

export function samplePdf(pages = 6): Uint8Array {
  const objects: string[] = [];
  const add = (body: string) => objects.push(body);
  add('<< /Type /Catalog /Pages 2 0 R >>');
  add(''); // the page tree, once the pages are known
  add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  add('<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman >>');
  const kids: number[] = [];
  for (let i = 0; i < pages; i++) {
    let text = `BT /F2 28 Tf 72 720 Td (Field Notes on Salt) Tj ET\nBT /F1 12 Tf 72 690 Td (Page ${i + 1} of ${pages}) Tj ET\n`;
    for (let l = 0; l < 14; l++) {
      text += `BT /F2 14 Tf 72 ${640 - l * 24} Td (${LINES[(i + l) % LINES.length]}) Tj ET\n`;
    }
    text += '0.8 0.6 0.2 rg 72 120 468 6 re f\n';
    add(`<< /Length ${text.length} >>\nstream\n${text}endstream`);
    const content = objects.length;
    add(
      `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${content} 0 R >>`,
    );
    kids.push(objects.length);
  }
  // An outline (Part one with a section, Part two, the ledger) so the contents sheet has something to show.
  const o = objects.length + 1;
  const page = (n: number) => `${kids[Math.min(n, kids.length) - 1]} 0 R`;
  add(`<< /Type /Outlines /First ${o + 1} 0 R /Last ${o + 4} 0 R /Count 4 >>`);
  add(
    `<< /Title (Part one: the brine) /Parent ${o} 0 R /Next ${o + 3} 0 R /First ${o + 2} 0 R /Last ${o + 2} 0 R /Count 1 /Dest [${page(1)} /Fit] >>`,
  );
  add(`<< /Title (The crust) /Parent ${o + 1} 0 R /Dest [${page(2)} /Fit] >>`);
  add(
    `<< /Title (Part two: the rakes) /Parent ${o} 0 R /Prev ${o + 1} 0 R /Next ${o + 4} 0 R /Dest [${page(4)} /Fit] >>`,
  );
  add(`<< /Title (The ledger) /Parent ${o} 0 R /Prev ${o + 3} 0 R /Dest [${page(6)} /Fit] >>`);
  objects[0] = `<< /Type /Catalog /Pages 2 0 R /Outlines ${o} 0 R >>`;
  objects[1] = `<< /Type /Pages /Count ${pages} /Kids [${kids.map((k) => `${k} 0 R`).join(' ')}] >>`;
  let out = '%PDF-1.4\n';
  const offsets: number[] = [];
  objects.forEach((body, i) => {
    offsets.push(out.length);
    out += `${i + 1} 0 obj\n${body}\nendobj\n`;
  });
  const xref = out.length;
  out += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (const o of offsets) out += `${String(o).padStart(10, '0')} 00000 n \n`;
  out += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return new TextEncoder().encode(out);
}

/** An object URL for the sample, made once. */
let url: string | undefined;
export function samplePdfUrl(): string {
  url ??= URL.createObjectURL(new Blob([samplePdf() as BlobPart], { type: 'application/pdf' }));
  return url;
}
