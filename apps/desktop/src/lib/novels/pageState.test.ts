import { describe, expect, it } from 'vitest';
import fixture from '../../../../../contracts/fixtures/novels/page/page-states.json';
import { novelPageState, type PageInput } from './pageState';

describe('novelPageState (contracts/fixtures/novels/page/page-states.json)', () => {
  for (const c of fixture.cases) {
    it(c.name, () => {
      expect(novelPageState(c.input as PageInput)).toEqual(c.expected);
    });
  }

  it('together: a web novel and its downloaded book are told apart by their own fields', () => {
    const web = fixture.cases.find((c) => c.name === fixture.together.web.replace(/^case '|'$/g, ''))!;
    const book = fixture.cases.find((c) => c.name === fixture.together.book.replace(/^case '|'$/g, ''))!;
    expect(novelPageState(web.input as PageInput).entry).toBe('web');
    expect(novelPageState(book.input as PageInput).entry).toBe('book');
  });

  it('the plugin hint never matters: only the stored format does', () => {
    const base = { url: 'sha256:ab', hasBookFiles: true, chapterCount: 1, fileMissing: false };
    expect(novelPageState({ ...base, fileFormat: 'epub' }).primary).toBe('openEpub');
    expect(novelPageState({ ...base, fileFormat: 'PDF' }).primary).toBe('openPdf');
  });
});
