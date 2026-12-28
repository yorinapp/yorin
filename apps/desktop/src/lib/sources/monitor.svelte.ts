import { api } from '$lib/api';
import { ui } from '$lib/stores/ui.svelte';
import {
  CHECK_TIMEOUT,
  append,
  classify,
  isDue,
  isSeriesGone,
  networkAllows,
  pickSeries,
  shouldAlert,
  statusOf,
  type CheckStatus,
  type HealthRecord,
  type Operation,
} from './monitor';

const K = {
  records: 'yorin.health.records',
  last: 'yorin.health.last',
  turns: 'yorin.health.turns',
  on: 'yorin.health.on',
};

const read = <T>(key: string, fallback: T): T => {
  try {
    const v = localStorage.getItem(key);
    return v === null ? fallback : (JSON.parse(v) as T);
  } catch {
    return fallback;
  }
};
const write = (key: string, v: unknown) => {
  try {
    localStorage.setItem(key, JSON.stringify(v));
  } catch {
    /* private mode */
  }
};

/** Rejects after `ms` even when the request ignores cancellation. */
export function withTimeout<T>(p: Promise<T>, ms: number): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('The source took too long to answer.')), ms);
    p.then(
      (v) => (clearTimeout(t), resolve(v)),
      (e) => (clearTimeout(t), reject(e)),
    );
  });
}

/** Each source's recent outcomes on this device, the daily check, and its on/off switch (iOS `SourceHealthMonitor`). */
class HealthMonitor {
  records = $state<Record<string, HealthRecord>>({});
  checking = $state<Record<string, boolean>>({});
  lastCheck = $state<number | null>(null);
  /** Settings: "Daily source health check", on by default. */
  enabled = $state(true);
  #turns: Record<string, number> = {};
  #running = false;
  #loaded = false;

  load() {
    if (this.#loaded || typeof localStorage === 'undefined') return;
    this.#loaded = true;
    this.records = read(K.records, {});
    this.lastCheck = read<number | null>(K.last, null);
    this.#turns = read(K.turns, {});
    this.enabled = read(K.on, true);
  }

  setEnabled(on: boolean) {
    this.enabled = on;
    write(K.on, on);
  }

  status(sourceId: string): CheckStatus {
    return statusOf(this.records[sourceId]);
  }

  /** Records one request's outcome (a cancelled request says nothing about the source). */
  record(sourceId: string, operation: Operation, error?: unknown) {
    const now = Date.now();
    let outcome = { date: now, operation };
    if (error !== undefined) {
      const c = classify(error);
      if (!c) return;
      outcome = { ...outcome, error: c.kind, code: c.code, message: c.message } as typeof outcome;
    }
    this.records = { ...this.records, [sourceId]: append(this.records[sourceId], outcome) };
    write(K.records, this.records);
  }

  /** The daily check, when it is on, a day has passed and the network allows it. */
  async runDailyIfDue(now = Date.now()) {
    if (this.#running || !isDue(this.enabled, this.lastCheck, now)) return;
    if (!networkAllows(navigator as Parameters<typeof networkAllows>[0])) return;
    this.lastCheck = now;
    write(K.last, now);
    await this.check();
  }

  /** Checks every source with library series (or one): one series each, one source at a time, with a timeout. */
  async check(only?: string) {
    if (this.#running && !only) return;
    const wasRunning = this.#running;
    this.#running = true;
    try {
      const [library, infos] = await Promise.all([api.library(), api.sources()]);
      const local = new Set(infos.filter((s) => s.isLocal).map((s) => s.id));
      // eslint-disable-next-line svelte/prefer-svelte-reactivity -- local to this call.
      const bySource = new Map<string, typeof library>();
      for (const e of library) {
        if (local.has(e.sourceId) || (only && e.sourceId !== only)) continue;
        bySource.set(e.sourceId, [...(bySource.get(e.sourceId) ?? []), e]);
      }
      const before = new Map([...bySource.keys()].map((id) => [id, this.status(id)]));
      for (const [id, items] of bySource) {
        if (this.checking[id]) continue;
        const turn = this.#turns[id] ?? 0;
        this.#turns[id] = turn + 1;
        write(K.turns, this.#turns);
        const item = pickSeries(items, turn);
        if (!item) continue;
        this.checking = { ...this.checking, [id]: true };
        try {
          try {
            await withTimeout(api.remoteChapters(item.id), CHECK_TIMEOUT);
          } catch (e) {
            // The series may be gone from the site; the source is judged by its popular list then
            if (!isSeriesGone(e)) throw e;
            await withTimeout(api.popular(id, 1), CHECK_TIMEOUT);
          }
          this.record(id, 'healthCheck');
        } catch (e) {
          this.record(id, 'healthCheck', e);
        }
        this.checking = { ...this.checking, [id]: false };
      }
      for (const [id, items] of bySource) {
        const now = this.status(id);
        if (!shouldAlert(before.get(id) ?? 'unknown', now)) continue;
        const name = items[0]?.sourceName || `Source ${id}`;
        ui.toast({
          title:
            now === 'needsCloudflare'
              ? `${name} needs a check in the browser`
              : now === 'dead'
                ? `${name} has been failing for a week`
                : `${name} is failing`,
          detail: `${items.length} ${items.length === 1 ? 'series' : 'series'} affected. See Source health.`,
          tone: 'danger',
        });
      }
    } finally {
      this.#running = wasRunning;
    }
  }
}

export const healthMonitor = new HealthMonitor();
