import type { NovelFilterDef, NovelFilterValues } from './api';

/** `XCheckbox` values: options to include and to exclude. */
export type XValue = { include: string[]; exclude: string[] };

const sameJson = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/** The value a control shows: the user's change, else the plugin's default. */
export function currentValue(def: NovelFilterDef, values: NovelFilterValues, key: string): unknown {
  return key in values ? values[key]!.value : def.value;
}

/** A change; setting a filter back to its default drops it, so `values` holds only what differs. */
export function withValue(
  defs: Record<string, NovelFilterDef>,
  values: NovelFilterValues,
  key: string,
  value: unknown,
): NovelFilterValues {
  const def = defs[key];
  if (!def) return values;
  const next = { ...values };
  if (sameJson(value, def.value)) delete next[key];
  else next[key] = { type: def.type, value };
  return next;
}

/** How many filters differ from the defaults (the badge on the Filters button). */
export const activeCount = (values: NovelFilterValues) => Object.keys(values).length;

/** Cycles an XCheckbox option: off, include, exclude, off. */
export function cycleX(v: XValue | undefined, option: string): XValue {
  const include = v?.include ?? [];
  const exclude = v?.exclude ?? [];
  if (include.includes(option))
    return { include: include.filter((x) => x !== option), exclude: [...exclude, option] };
  if (exclude.includes(option)) return { include, exclude: exclude.filter((x) => x !== option) };
  return { include: [...include, option], exclude };
}

export function toggleIn(list: string[] | undefined, option: string): string[] {
  const l = list ?? [];
  return l.includes(option) ? l.filter((x) => x !== option) : [...l, option];
}
