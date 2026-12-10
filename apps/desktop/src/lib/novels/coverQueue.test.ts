import { describe, expect, it } from 'vitest';
import fixture from '../../../../../contracts/fixtures/novels/details/cover-cases.json';
import { LookupQueue } from './coverQueue';

function deferred<T>() {
  let resolve!: (v: T) => void;
  let reject!: (e: unknown) => void;
  const promise = new Promise<T>((a, b) => ((resolve = a), (reject = b)));
  return { promise, resolve, reject };
}
const tick = () => new Promise((r) => setTimeout(r, 0));

describe('LookupQueue (cover-cases.json, queue)', () => {
  it('never has more than the contract limit in flight', async () => {
    const pending = new Map<string, ReturnType<typeof deferred<string | null>>>();
    let max = 0;
    const q: LookupQueue<string | null> = new LookupQueue(
      (k) => {
        const d = deferred<string | null>();
        pending.set(k, d);
        max = Math.max(max, q.inFlight);
        return d.promise;
      },
      () => void 0,
      fixture.queue.maxInFlight,
    );
    for (const k of ['a', 'b', 'c', 'd', 'e']) q.ask(k);
    expect(q.inFlight).toBe(2);
    pending.get('a')!.resolve('x');
    await tick();
    expect(q.inFlight).toBe(2);
    for (const k of ['b', 'c', 'd', 'e']) {
      await tick();
      pending.get(k)?.resolve(null);
    }
    await tick();
    await tick();
    expect(max).toBeLessThanOrEqual(2);
    expect(q.inFlight).toBe(0);
    expect(q.get('e')).toBeNull();
  });

  it('looks a key up once, keeping misses, and ignores asks while it waits', async () => {
    const calls: string[] = [];
    const q = new LookupQueue<string | null>(
      async (k) => (calls.push(k), null),
      () => void 0,
    );
    q.ask('a');
    q.ask('a');
    await tick();
    q.ask('a');
    expect(calls).toEqual(['a']);
    expect(q.get('a')).toBeNull();
  });

  it('retries a failed lookup only when asked again', async () => {
    let n = 0;
    const q = new LookupQueue<string | null>(
      async () => {
        if (n++ === 0) throw new Error('offline');
        return 'cover';
      },
      () => void 0,
    );
    q.ask('a');
    await tick();
    expect(q.get('a')).toBeUndefined();
    q.ask('a');
    await tick();
    expect(q.get('a')).toBe('cover');
  });
});
