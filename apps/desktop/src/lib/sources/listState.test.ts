import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { listState } from './listState';

const file = resolve(process.cwd(), '../../contracts/fixtures/sources/resilience/empty-cases.json');
const fixture = JSON.parse(readFileSync(file, 'utf8')) as {
  cases: { name: string; page: number; itemCount: number; hasSite: boolean; expected: unknown }[];
};

describe('listState (resilience contract)', () => {
  for (const c of fixture.cases) {
    it(c.name, () => expect(listState(c.page, c.itemCount, c.hasSite)).toEqual(c.expected));
  }
});
