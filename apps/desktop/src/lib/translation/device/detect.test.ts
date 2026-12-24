import { describe, expect, it } from 'vitest';
import { guessLanguage } from './detect';

describe('guessLanguage', () => {
  it('reads scripts', () => {
    expect(guessLanguage(['おはようございます。', '昨日の夜、星が湖に落ちた。'])).toBe('ja');
    expect(guessLanguage(['안녕하세요, 오늘 어때요?'])).toBe('ko');
    expect(guessLanguage(['مرحبا كيف حالك اليوم'])).toBe('ar');
    expect(guessLanguage(['Привет, как дела сегодня?'])).toBe('ru');
    expect(guessLanguage(['今天天气很好，我们去公园吧。'])).toBe('zh-Hans');
  });
  it('tells Latin languages apart by common words', () => {
    expect(guessLanguage(['The star fell into the lake and you were not there.'])).toBe('en');
    expect(guessLanguage(['Había una vez un faro que miraba las estrellas con los niños.'])).toBe('es');
    expect(guessLanguage(['Je ne sais pas ce que vous voulez dans cette maison.'])).toBe('fr');
  });
  it('gives up on too little', () => {
    expect(guessLanguage(['♪'])).toBeNull();
    expect(guessLanguage([''])).toBeNull();
  });
});
