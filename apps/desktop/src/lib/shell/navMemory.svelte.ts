import { sectionFor, type SectionId } from '$lib/nav';

/**
 * Which sidebar section a page belongs to, and the last page seen in each section (per mode).
 *
 * A title page (`/title/…`, `/manga/…`) has no section of its own: it belongs to the section it was opened from
 * (Discover, Search, Library…), so that section stays highlighted and clicking it again brings the title back.
 * A title opened from Home belongs to Library when it's in the library. Clicking the section you are already in
 * goes to its first page.
 */
export function isDetail(pathname: string): boolean {
  return pathname.startsWith('/title') || pathname.startsWith('/manga');
}

export class NavMemory {
  /** Bumped on every change, so the sidebar's highlight follows. */
  version = $state(0);
  /** Page (path + query) → the section it was opened in. */
  // Plain maps on purpose: `version` is what the UI tracks.
  // eslint-disable-next-line svelte/prefer-svelte-reactivity
  private owner = new Map<string, SectionId>();
  /** `<mode>:<section>` → the last page shown in that section. */
  // eslint-disable-next-line svelte/prefer-svelte-reactivity
  private last = new Map<string, string>();

  private static key(url: { pathname: string; search: string }): string {
    return url.pathname + url.search;
  }

  /** The section a page shows under: its own, or for a title page the one it was opened from (Library if unknown). */
  sectionOf(url: { pathname: string; search: string }): SectionId | null {
    if (!isDetail(url.pathname)) return sectionFor(url.pathname);
    return this.owner.get(NavMemory.key(url)) ?? 'library';
  }

  /** Records a navigation: a title page takes the section of the page it came from; that section remembers it. */
  visit(
    from: { pathname: string; search: string } | null,
    to: { pathname: string; search: string },
    mode: string,
  ): void {
    const toKey = NavMemory.key(to);
    if (isDetail(to.pathname) && !this.owner.has(toKey)) {
      const origin = from ? this.sectionOf(from) : null;
      this.owner.set(toKey, origin && origin !== 'settings' ? origin : 'library');
    }
    const section = this.sectionOf(to);
    if (section) this.last.set(`${mode}:${section}`, toKey);
    this.version++;
  }

  /** A title page opened from Home that is in the library moves under Library. */
  claimForLibrary(url: { pathname: string; search: string }, mode: string): void {
    const key = NavMemory.key(url);
    if (this.owner.get(key) !== 'home') return;
    this.owner.set(key, 'library');
    this.last.set(`${mode}:library`, key);
    if (this.last.get(`${mode}:home`) === key) this.last.delete(`${mode}:home`);
    this.version++;
  }

  /**
   * Where clicking a section goes: its first page when you're already in it (or nothing was seen there), else the
   * last page seen in it.
   */
  target(section: SectionId, home: string, current: SectionId | null, mode: string): string {
    if (current === section) return home;
    return this.last.get(`${mode}:${section}`) ?? home;
  }
}

export const navMemory = new NavMemory();
