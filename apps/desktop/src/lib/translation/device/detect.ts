/**
 * A guess at the language of some text, for On device translation with "Detect" (the models need a source language).
 * Scripts decide where they can (kana → Japanese, hangul → Korean, ...); Latin text is told apart by common words.
 * Returns a Yorin language code, or null when it cannot tell.
 */
const SCRIPTS: [string, RegExp][] = [
  ['ja', /[぀-ヿㇰ-ㇿ]/g],
  ['ko', /[가-힯ᄀ-ᇿ]/g],
  ['ar', /[؀-ۿݐ-ݿ]/g],
  ['he', /[֐-׿]/g],
  ['ru', /[Ѐ-ӿ]/g],
  ['el', /[Ͱ-Ͽ]/g],
  ['th', /[฀-๿]/g],
  ['hi', /[ऀ-ॿ]/g],
];
const HAN = /[㐀-鿿]/g;

const WORDS: Record<string, string[]> = {
  en: ['the', 'and', 'you', 'that', 'was', 'for', 'are', 'with', 'this', 'have', 'not', 'what'],
  es: ['el', 'la', 'que', 'de', 'los', 'una', 'por', 'con', 'para', 'es', 'pero', 'como', 'está'],
  fr: ['le', 'les', 'des', 'est', 'une', 'que', 'pas', 'pour', 'vous', 'nous', 'dans', 'je', 'ce'],
  de: ['der', 'die', 'das', 'und', 'ist', 'nicht', 'ich', 'sie', 'mit', 'ein', 'den', 'zu', 'auf'],
  it: ['il', 'che', 'non', 'per', 'una', 'sono', 'con', 'del', 'della', 'gli', 'questo', 'ma'],
  pt: ['que', 'não', 'uma', 'para', 'com', 'os', 'por', 'mais', 'foi', 'ele', 'você', 'está'],
  nl: ['de', 'het', 'een', 'van', 'ik', 'niet', 'dat', 'je', 'met', 'voor', 'zijn', 'maar'],
};

export function guessLanguage(texts: string[]): string | null {
  const sample = texts.join(' ').slice(0, 4000);
  if (sample.trim().length === 0) return null;
  const counts = SCRIPTS.map(([code, re]) => [code, (sample.match(re) ?? []).length] as const);
  const han = (sample.match(HAN) ?? []).length;
  const top = counts.reduce((a, b) => (b[1] > a[1] ? b : a));
  const letters = sample.replace(/[\s\d\p{P}]/gu, '').length || 1;
  if (top[1] / letters > 0.15) return top[0];
  if (han / letters > 0.15) return 'zh-Hans';
  const words = sample.toLowerCase().match(/[\p{L}']+/gu) ?? [];
  let best: [string, number] = ['', 0];
  for (const [code, list] of Object.entries(WORDS)) {
    const set = new Set(list);
    const score = words.filter((w) => set.has(w)).length;
    if (score > best[1]) best = [code, score];
  }
  return best[1] >= 2 ? best[0] : null;
}
