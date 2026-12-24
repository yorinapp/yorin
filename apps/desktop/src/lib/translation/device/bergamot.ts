import { translationApi } from '../index';
import { guessLanguage } from './detect';

/**
 * Mozilla's Bergamot translation models, run on the CPU in a worker (`static/bergamot`). The model files are
 * downloaded by the core into the app data folder and handed over as bytes when a pair is first used; a language
 * with no direct pair goes through English.
 */
type Pending = { resolve: (v: unknown) => void; reject: (e: Error) => void };

class BergamotEngine {
  #worker: Worker | null = null;
  #calls = new Map<number, Pending>();
  #id = 0;
  #ready: Promise<void> | null = null;
  #loaded = new Map<string, Promise<void>>();

  #post<T>(name: string, ...args: unknown[]): Promise<T> {
    return this.#post2<T>(name, [], ...args);
  }

  #post2<T>(name: string, transfer: Transferable[], ...args: unknown[]): Promise<T> {
    const id = ++this.#id;
    return new Promise<T>((resolve, reject) => {
      this.#calls.set(id, { resolve: resolve as (v: unknown) => void, reject });
      this.#worker!.postMessage({ id, name, args }, transfer);
    });
  }

  #init(): Promise<void> {
    this.#ready ??= (async () => {
      const worker = new Worker('/bergamot/translator-worker.js');
      worker.onmessage = (e: MessageEvent<{ id: number; result?: unknown; error?: { message: string } }>) => {
        const p = this.#calls.get(e.data.id);
        if (!p) return;
        this.#calls.delete(e.data.id);
        if (e.data.error) p.reject(new Error(e.data.error.message));
        else p.resolve(e.data.result);
      };
      worker.onerror = (e) => {
        for (const p of this.#calls.values())
          p.reject(new Error(e.message || 'The translation engine crashed'));
        this.#calls.clear();
        this.#worker = null;
        this.#ready = null;
        this.#loaded.clear();
      };
      this.#worker = worker;
      await this.#post('initialize', { useNativeIntGemm: false, cacheSize: 0 });
    })();
    return this.#ready;
  }

  #load(from: string, to: string): Promise<void> {
    const key = `${from}>${to}`;
    let p = this.#loaded.get(key);
    if (!p) {
      p = (async () => {
        const [model, shortlist] = await Promise.all([
          translationApi.deviceFile(from, to, 'model'),
          translationApi.deviceFile(from, to, 'lex'),
        ]);
        const transfer: Transferable[] = [model, shortlist];
        let vocabs: ArrayBuffer[];
        try {
          // One vocabulary for both sides: the worker tells the two apart by object identity, so it is one buffer.
          const shared = await translationApi.deviceFile(from, to, 'vocab');
          vocabs = [shared, shared];
          transfer.push(shared);
        } catch {
          const [src, trg] = await Promise.all([
            translationApi.deviceFile(from, to, 'srcvocab'),
            translationApi.deviceFile(from, to, 'trgvocab'),
          ]);
          vocabs = [src, trg];
          transfer.push(src, trg);
        }
        await this.#post2('loadTranslationModel', transfer, { from, to }, { model, shortlist, vocabs });
      })().catch((e) => {
        this.#loaded.delete(key);
        throw e;
      });
      this.#loaded.set(key, p);
    }
    return p;
  }

  /** Drops a pair from memory (it was deleted). */
  async forget(from: string, to: string) {
    this.#loaded.delete(`${from}>${to}`);
    if (this.#worker) await this.#post('freeTranslationModel', { from, to }).catch(() => {});
  }

  /** Translates plain texts. `source` may be `auto`: guessed from the text among the downloaded pairs. */
  async translate(source: string, target: string, texts: string[]): Promise<string[]> {
    const pairs = (await translationApi.devicePairs()).filter((p) => p.installed);
    const from = source === 'auto' ? guessLanguage(texts) : source;
    if (!from) throw new Error('Choose the original language: it can not be detected for this text.');
    if (from === target) return texts;
    const direct = pairs.find((p) => p.from === from && p.to === target);
    const hops: [string, string][] = direct
      ? [[from, target]]
      : pairs.some((p) => p.from === from && p.to === 'en') &&
          pairs.some((p) => p.from === 'en' && p.to === target)
        ? [
            [from, 'en'],
            ['en', target],
          ]
        : [];
    if (hops.length === 0) {
      const name = (c: string) => pairs.find((p) => p.from === c)?.fromName ?? c;
      throw new Error(
        `No downloaded model for ${name(from)} → ${name(target)}. Download it in Settings › Translation.`,
      );
    }
    await this.#init();
    for (const [f, t] of hops) await this.#load(f, t);
    const out: string[] = [];
    const size = 40;
    for (let i = 0; i < texts.length; i += size) {
      const part = texts.slice(i, i + size);
      const res = await this.#post<{ target: { text: string } }[]>('translate', {
        models: hops.map(([f, t]) => ({ from: f, to: t })),
        // Empty texts break the engine; they come back as they are.
        texts: part.map((text) => ({ text: text.trim() ? text : ' ', html: false })),
      });
      res.forEach((r, k) => out.push(part[k]?.trim() ? r.target.text : (part[k] ?? '')));
    }
    return out;
  }
}

export const bergamot = new BergamotEngine();

let started = false;
/** Answers the core's on-device jobs (`translation://device`) with the worker. Call once at startup. */
export function startDeviceBridge() {
  if (started) return;
  started = true;
  void translationApi.onDeviceJob(async (job) => {
    try {
      const texts = await bergamot.translate(job.source, job.target, job.texts);
      await translationApi.deviceReply(job.id, texts, null);
    } catch (e) {
      await translationApi.deviceReply(job.id, null, e instanceof Error ? e.message : String(e));
    }
  });
}
