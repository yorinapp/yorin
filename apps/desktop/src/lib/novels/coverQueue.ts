/**
 * The lazy lookup of catalog covers (`contracts/fixtures/novels/details/cover-cases.json`, "queue"): at most `limit`
 * lookups in flight, in the order they were asked; a key is looked up once (a result, `null` included, is kept); a
 * failure is not kept, so a later ask tries again.
 */
export class LookupQueue<V> {
  private results = new Map<string, V>();
  private asked = new Set<string>();
  private waiting: string[] = [];
  private flying = 0;

  constructor(
    private run: (key: string) => Promise<V>,
    private done: (key: string, value: V) => void,
    readonly limit = 2,
  ) {}

  get(key: string): V | undefined {
    return this.results.get(key);
  }

  get inFlight(): number {
    return this.flying;
  }

  /** Asks for `key`: nothing happens when it is known, waiting or running. */
  ask(key: string) {
    if (this.results.has(key) || this.asked.has(key)) return;
    this.asked.add(key);
    this.waiting.push(key);
    this.pump();
  }

  private pump() {
    while (this.flying < this.limit && this.waiting.length) {
      const key = this.waiting.shift()!;
      this.flying++;
      this.run(key)
        .then(
          (v) => {
            this.results.set(key, v);
            this.done(key, v);
          },
          () => void 0,
        )
        .finally(() => {
          this.flying--;
          this.asked.delete(key);
          this.pump();
        });
    }
  }
}
