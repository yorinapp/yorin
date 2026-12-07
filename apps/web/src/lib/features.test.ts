import { describe, expect, it } from 'vitest';
import { areas, platforms, statusOn, type Feature } from './features.ts';

const all = areas.flatMap((a) => a.features);
const statuses = ['available', 'soon', 'no'];

describe('features data', () => {
  it('has unique feature and area ids', () => {
    const f = all.map((x) => x.id);
    expect(new Set(f).size).toBe(f.length);
    const a = areas.map((x) => x.id);
    expect(new Set(a).size).toBe(a.length);
  });

  it('gives every area at least one feature', () => {
    for (const a of areas) expect(a.features.length, a.id).toBeGreaterThan(0);
  });

  it('resolves a valid status for every feature and platform', () => {
    for (const f of all)
      for (const p of platforms) expect(statuses, `${f.id}/${p.id}`).toContain(statusOn(f, p.id));
  });

  it('expands desktop to mac, windows and linux, and tv defaults to android', () => {
    const f: Feature = {
      id: 'x',
      name: 'x',
      text: 'x',
      on: { ios: 'no', android: 'soon', desktop: 'available' },
    };
    expect(statusOn(f, 'mac')).toBe('available');
    expect(statusOn(f, 'windows')).toBe('available');
    expect(statusOn(f, 'linux')).toBe('available');
    expect(statusOn(f, 'androidTv')).toBe('soon');
    const g: Feature = { ...f, on: { ...f.on, tv: 'no', linux: 'soon' } };
    expect(statusOn(g, 'androidTv')).toBe('no');
    expect(statusOn(g, 'linux')).toBe('soon');
    expect(statusOn(g, 'mac')).toBe('available');
  });

  it('keeps internals and the social build out of the text', () => {
    const texts = [
      ...areas.flatMap((a) => [a.title, a.text]),
      ...all.flatMap((f) => [f.name, f.text, f.note ?? '']),
    ];
    const bad = [
      /\/[A-Za-z][\w-]*\.[A-Za-z]{1,5}\b/,
      /\.swift/,
      /\.kt\b/,
      /src\//,
      /App\//,
      /⚠/,
      /friends|league|arena/i,
    ];
    for (const t of texts) for (const re of bad) expect(t, `${re}`).not.toMatch(re);
  });
});
