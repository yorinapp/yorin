-- Novels (docs/NOVELS_PLAN.md, "Data, backup, sync"): library rows of kind 'novel', item keys `novel:<source>:<url>`.
-- Categories carry their kind in the key (`novel:<name>`) and need no change. Progress rows are untouched: a novel
-- chapter's data is {read, locator, progress} and position_ms carries round(progress × 1,000,000) for the tie-break.
-- Older clients skip item keys they do not know, so this is safe to deploy before any client writes novels.

alter table public.library_items drop constraint if exists library_items_kind_check;
alter table public.library_items
  add constraint library_items_kind_check check (kind in ('manga', 'anime', 'movie', 'tv', 'novel'));
