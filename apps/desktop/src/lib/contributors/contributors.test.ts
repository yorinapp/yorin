import { describe, expect, it } from 'vitest';
import fixtures from '../../../../../contracts/fixtures/contributors/cases.json';
import { credit, groupContributors, parseContributors } from './contributors';

interface Case {
  name: string;
  input: unknown;
  expect: null | {
    code: string[];
    ideas: string[];
    platforms?: Record<string, string>;
    urls?: Record<string, string | null>;
    avatars?: Record<string, string | null>;
    credit?: Record<string, string | null>;
  };
}

const file = fixtures as unknown as { cases: Case[] };

describe('contributors fixtures', () => {
  for (const c of file.cases) {
    it(c.name, () => {
      const people = parseContributors(c.input);
      if (c.expect === null) {
        expect(people).toBeNull();
        return;
      }
      expect(people).not.toBeNull();
      const all = people!;
      const g = groupContributors(all);
      expect(g.code.map((p) => p.id)).toEqual(c.expect.code);
      expect(g.ideas.map((p) => p.id)).toEqual(c.expect.ideas);
      for (const [id, v] of Object.entries(c.expect.platforms ?? {}))
        expect(all.find((p) => p.id === id)?.platform).toBe(v);
      for (const [id, v] of Object.entries(c.expect.urls ?? {}))
        expect(all.find((p) => p.id === id)?.url).toBe(v);
      for (const [id, v] of Object.entries(c.expect.avatars ?? {}))
        expect(all.find((p) => p.id === id)?.avatar).toBe(v);
      for (const [f, v] of Object.entries(c.expect.credit ?? {})) expect(credit(f, all)?.id ?? null).toBe(v);
    });
  }
});

describe('avatar hosts', () => {
  const one = (avatar: string) =>
    parseContributors({ version: 1, contributors: [{ id: 'a', name: 'A', avatar }] })![0]!.avatar;
  it('keeps the pinned hosts and nulls the rest', () => {
    expect(one('https://styles.redditmedia.com/x.jpg')).toBe('https://styles.redditmedia.com/x.jpg');
    expect(one('https://cdn.discordapp.com/a.png')).not.toBeNull();
    expect(one('https://example.invalid/a.png')).toBeNull();
    expect(one('http://styles.redditmedia.com/x.jpg')).toBeNull();
  });
});
