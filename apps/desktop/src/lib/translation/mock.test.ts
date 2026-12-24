import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { AI_MODEL_ROWS } from './mock';

describe('on-device AI model catalogue', () => {
  it('matches contracts/fixtures/translation/device-models.json', () => {
    const fixture = JSON.parse(
      readFileSync(resolve(process.cwd(), '../../contracts/fixtures/translation/device-models.json'), 'utf8'),
    );
    const want = fixture.models.map((m: Record<string, unknown>) => ({
      id: m.id,
      name: m.name,
      blurb: m.blurb,
      bytes: m.bytes,
      licence: m.licence,
      minMemoryGb: m.minMemoryGB,
    }));
    expect(AI_MODEL_ROWS).toEqual(want);
  });
});
