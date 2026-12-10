import { describe, expect, it } from 'vitest';
import { MemoryAnnotationStore, byPosition } from './annotations';

const loc = (block: number, offset = 0) => ({ chapter: '1', block, offset, progression: 0 });

describe('MemoryAnnotationStore', () => {
  it('adds, lists per novel, updates and removes', async () => {
    const s = new MemoryAnnotationStore();
    const a = await s.add({
      novelId: 1,
      chapterId: 10,
      chapterUrl: 'u10',
      kind: 'highlight',
      locator: loc(2),
      text: 'x'.repeat(1200),
      color: 9,
    });
    await s.add({
      novelId: 2,
      chapterId: 20,
      chapterUrl: 'u20',
      kind: 'bookmark',
      locator: loc(0),
      text: 'y',
    });
    expect(a.text.length).toBe(1000);
    expect(a.color).toBe(3);
    expect((await s.list(1)).length).toBe(1);
    expect((await s.update(a.id, { note: 'hi', color: 1 }))?.note).toBe('hi');
    expect((await s.list(1))[0]!.color).toBe(1);
    await s.remove(a.id);
    expect(await s.list(1)).toEqual([]);
    expect(await s.update(999, { note: 'x' })).toBeNull();
  });
  it('lists copies, so callers cannot change the store', async () => {
    const s = new MemoryAnnotationStore();
    await s.add({ novelId: 1, chapterId: 1, chapterUrl: 'u1', kind: 'bookmark', locator: loc(1), text: 'a' });
    (await s.list(1))[0]!.note = 'changed';
    expect((await s.list(1))[0]!.note).toBe('');
  });
  it('sorts by chapter order then position', () => {
    const order = (id: number) => ({ 1: 0, 2: 1 })[id as 1 | 2] ?? 9;
    const mk = (chapterId: number, block: number) => ({ chapterId, locator: loc(block), id: 0 }) as never;
    const list = [mk(2, 1), mk(1, 5), mk(1, 2)].sort(byPosition(order));
    expect(
      list.map((a: { chapterId: number; locator: { block: number } }) => [a.chapterId, a.locator.block]),
    ).toEqual([
      [1, 2],
      [1, 5],
      [2, 1],
    ]);
  });
});
