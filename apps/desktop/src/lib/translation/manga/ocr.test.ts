import { describe, expect, it } from 'vitest';
import type { MangaLine } from '../types';
import { cleanLine, denoise, setFor, worthKeeping } from './ocr';

const L = (text: string): MangaLine => ({ x: 0, y: 0, w: 0.1, h: 0.1, text, confidence: 0.9 });

describe('page text cleaning', () => {
  it('joins spaced CJK characters and keeps Latin words apart', () => {
    expect(cleanLine('潮 が いつ もより   ')).toBe('潮がいつもより');
    expect(cleanLine('Then we  go down')).toBe('Then we go down');
    expect(cleanLine('明日 and 港')).toBe('明日 and 港');
  });
  it('drops marks and uncertain noise', () => {
    expect(worthKeeping('ーー上', 0.29)).toBe(true);
    expect(worthKeeping('ーー上', 0.1)).toBe(false);
    expect(worthKeeping('... ~ !!', 0.9)).toBe(false);
    expect(worthKeeping('I never said', 0.93)).toBe(true);
  });
  it('drops Latin scraps on Japanese pages and keeps English balloons', () => {
    const out = denoise([
      L('AR'),
      L('何かが来るIl'),
      L('| was afraid'),
      L('I never said'),
      L('港で待っている。'),
    ]).map((l) => l.text);
    expect(out).toEqual(['何かが来る!', 'I was afraid', 'I never said', '港で待っている。']);
    // Nothing is dropped from an English page.
    expect(denoise([L('OK'), L('Hello there')]).map((l) => l.text)).toEqual(['OK', 'Hello there']);
  });
  it('picks the data set for a source language', () => {
    expect(setFor('ja')).toBe('ja');
    expect(setFor('zh')).toBe('zh-Hans');
    expect(setFor('zh-Hant')).toBe('zh-Hant');
    expect(setFor('en')).toBeNull();
    expect(setFor('auto')).toBeNull();
  });
});
