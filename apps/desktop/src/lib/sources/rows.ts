import type { MenuItem } from '$lib/ds/components/contextmenu.svelte';
import type { Health } from './health';
import type { ManageItem, ManageTab } from './manage';
import { groupSources, opens, rowDetail, visibleSources } from './languageGroups';

/** One installed thing on the page, whatever it is: an extension, an add-on, a plugin, a server, a built-in source. */
export interface SourceRow {
  key: string;
  /** What Remove acts on; null for a row that can't be removed (Local, built in). */
  item: ManageItem | null;
  name: string;
  iconUrl: string | null;
  /** A server or folder: a glyph on a coloured square instead of an icon. */
  glyph?: { icon: string; color: string };
  local?: boolean;
  /** MANGA, ANIME, MOVIES & TV, NOVEL, ADD-ON, SERVER, BOOKS, PLUGINS. */
  tag: string;
  tabs: ManageTab[];
  health: Health;
  /** The words after the status: "English · 20 titles in library". */
  meta: string;
  /** The source sheet's second line. */
  subtitle: string;
  /** Lines for the sheet's About block. */
  about: string[];
  /** Where Browse goes; null when there is nothing to browse (or it has several sources: use the menu). */
  href: string | null;
  /** The health action's button. */
  fix?: () => void | Promise<unknown>;
  update?: () => void | Promise<unknown>;
  /** The repo address (Share link). */
  shareUrl?: string;
  settings?: () => void;
  menu: () => MenuItem[];
  /** Spinner on the action while it runs. */
  busy?: boolean;
  /** Add-ons only: switch, and the add-on itself. */
  toggle?: { on: boolean; disabled: boolean; set: (v: boolean) => void };
  /**
   * What Browse pins and hides the row by: its decimal source IDs (an extension can have several; synced in setup
   * rows), or an add-on's key. None for a row Browse doesn't list.
   */
  choiceKeys?: string[];
  /** How the row groups with the same source in other languages; `meta` then leaves the language out. */
  grouping?: {
    lang: string;
    repo?: string | null;
    pkg?: string | null;
    variants: { lang: string; id: string; href: string | null }[];
  };
  /** Every installed thing behind a grouped row (Remove takes them all). */
  items?: ManageItem[];
  /** The language button of a grouped row. */
  language?: { key: string; current: string; languages: string[] };
}

/** The sidebar-style monogram colours of the boards come from the name, never from a stored colour. */
export const rowTone = (h: Health) => (h.tone === 'ok' ? 'plain' : h.tone);

/** One row per source: rows of the same source merge, in the language it opens in; hidden languages leave. */
export function groupRows(
  rows: SourceRow[],
  languages: string[],
  showEvery: boolean,
  lastUsed: (key: string) => string | undefined,
  label: (code: string) => string,
): SourceRow[] {
  const groups = groupSources(
    rows.flatMap((row) =>
      row.grouping
        ? [
            {
              id: row.key,
              name: row.name,
              lang: row.grouping.lang,
              repo: row.grouping.repo,
              pkg: row.grouping.pkg,
              row,
            },
          ]
        : [],
    ),
  );
  // Each group takes the place of its first row.
  const merged = new Map<string, SourceRow | null>();
  for (const g of groups) {
    const members = g.all.map((x) => x.row);
    const variants = members.flatMap((r) => r.grouping!.variants.map((v) => ({ ...v, row: r })));
    const visible = visibleSources(variants, languages, showEvery);
    const open = opens(visible, lastUsed(g.key));
    for (const r of members) merged.set(r.key, null);
    if (!open) continue;
    const base = open.row;
    const bad = members.find((r) => r.health.tone !== 'ok');
    const items = members.flatMap((r) => (r.item ? [r.item] : []));
    const updates = members.filter((r) => r.health.action === 'update' && r.update);
    merged.set(members[0]!.key, {
      ...base,
      name: g.name,
      health: (bad ?? base).health,
      fix: (bad ?? base).fix,
      update: updates.length
        ? async () => {
            for (const r of updates) await r.update!();
          }
        : base.update,
      busy: members.some((r) => r.busy),
      href: open.href,
      meta: [rowDetail(visible, label), base.meta].filter(Boolean).join(' · '),
      items,
      choiceKeys: [...new Set(members.flatMap((r) => r.choiceKeys ?? []))],
      language: { key: g.key, current: open.lang, languages: visible.map((v) => v.lang) },
    });
  }
  return rows.flatMap((r) => {
    const m = merged.get(r.key);
    return m === undefined ? [r] : m ? [m] : [];
  });
}
