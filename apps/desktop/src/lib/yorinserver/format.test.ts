import { describe, expect, it } from 'vitest';
import {
  aboutSize,
  downloadTotal,
  engineStatusLabel,
  otherTitlesAllOn,
  otherTitlesExtensions,
  parsePort,
  statusLine,
} from './format';
import { sampleRepos } from './mock';
import { createMockYorinServerApi } from './mock';

const MB = 1_048_576;

describe('sizes', () => {
  it('rounds to ten megabytes and says nothing when unknown', () => {
    expect(aboutSize(210 * MB)).toBe('about 210 MB');
    expect(aboutSize(183 * MB)).toBe('about 180 MB');
    expect(aboutSize(3 * MB)).toBe('about 3 MB');
    expect(aboutSize(1536 * MB)).toBe('about 1.5 GB');
    expect(aboutSize(0)).toBeNull();
  });

  it('adds Suwayomi only when Mihon is chosen', () => {
    const v = { downloadBytes: 27 * MB, suwayomiBytes: 183 * MB };
    expect(downloadTotal(v, true)).toBe(210 * MB);
    expect(downloadTotal(v, false)).toBe(27 * MB);
    expect(downloadTotal({ downloadBytes: 0, suwayomiBytes: 183 * MB }, true)).toBe(0);
  });
});

describe('ports', () => {
  it('accepts 1024 to 65535 only', () => {
    expect(parsePort(' 4610 ')).toBe(4610);
    expect(parsePort('1023')).toBeNull();
    expect(parsePort('65536')).toBeNull();
    expect(parsePort('46x0')).toBeNull();
    expect(parsePort('')).toBeNull();
  });
});

describe('status words', () => {
  it('describes each phase', async () => {
    const running = await createMockYorinServerApi('running').status();
    expect(statusLine(running)).toBe('Running · port 4610');
    expect(statusLine(await createMockYorinServerApi('off').status())).toBe('Off');
    expect(statusLine(await createMockYorinServerApi('downloading').status())).toBe(
      'Downloading the Yorin server · 46%',
    );
    expect(statusLine(await createMockYorinServerApi('failed').status())).toBe('Stopped');
    expect(running.engines.map(engineStatusLabel)).toEqual(['Off', 'Running']);
  });
});

describe('use for other titles', () => {
  it('lists the installed CloudStream extensions that report the setting', () => {
    const list = otherTitlesExtensions(sampleRepos(true));
    expect(list.map((e) => e.id)).toEqual(['ExampleProvider', 'ExampleShows', 'ExampleAnime']);
    expect(otherTitlesAllOn(list)).toBe(false);
    expect(otherTitlesAllOn(list.filter((e) => e.useForOtherTitles))).toBe(true);
    expect(otherTitlesAllOn([])).toBe(false);
  });

  it('is hidden for an engine that does not report it', () => {
    const repos = sampleRepos(true).map((r) => ({
      ...r,
      extensions: r.extensions.map((e) => ({ ...e, useForOtherTitles: undefined })),
    }));
    expect(otherTitlesExtensions(repos)).toEqual([]);
  });
});
