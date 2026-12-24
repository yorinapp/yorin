import type { MenuItem } from '$lib/ds/components/contextmenu.svelte';
import type { Health } from './health';
import type { ManageItem, ManageTab } from './manage';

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
}

/** The sidebar-style monogram colours of the boards come from the name, never from a stored colour. */
export const rowTone = (h: Health) => (h.tone === 'ok' ? 'plain' : h.tone);
