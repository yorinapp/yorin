import bundled from '../../../../../contracts/contributors.json';
import { parseContributors, type Contributor } from './contributors';

export const REMOTE_URL = 'https://raw.githubusercontent.com/yorinapp/yorin/main/contracts/contributors.json';
const CACHE_KEY = 'yorin.contributors';

function fromCache(): Contributor[] | null {
  try {
    const raw = localStorage.getItem(CACHE_KEY);
    return raw ? parseContributors(raw) : null;
  } catch {
    return null;
  }
}

/** Bundled list, replaced by the cached copy, then by the remote file when a page opens (one fetch per launch). Failures are silent. */
class ContributorsStore {
  people = $state<Contributor[]>(fromCache() ?? parseContributors(bundled) ?? []);
  #refreshed = false;

  async refresh(): Promise<void> {
    if (this.#refreshed) return;
    this.#refreshed = true;
    try {
      const res = await fetch(REMOTE_URL, { cache: 'no-store', signal: AbortSignal.timeout(15_000) });
      if (!res.ok) return;
      const text = await res.text();
      const list = parseContributors(text);
      if (!list) return;
      this.people = list;
      try {
        localStorage.setItem(CACHE_KEY, text);
      } catch {
        /* cache is optional */
      }
    } catch {
      /* keep what is shown */
    }
  }
}

export const contributors = new ContributorsStore();
