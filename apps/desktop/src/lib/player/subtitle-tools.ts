import type { SubtitleCatFile, SubtitleCatRelease, SubtitleOption } from '$lib/media/types';

import type { SubtitleTranslation } from '$lib/translation/subtitles.svelte';
import type { SubtitleCandidate } from '$lib/translation/types';

/** "Translate…" in the subtitle menu: what can be translated now and the running job. */
export interface SubtitleTranslateTools {
  readonly job: SubtitleTranslation;
  /** The session's text subtitles, the one in use first. */
  candidates(): SubtitleCandidate[];
  /** Subtitles exist but all of them are inside the video file. */
  embeddedOnly(): boolean;
}

/**
 * What the subtitle panel can do beyond the engine's tracks: online searches (OpenSubtitles through the subtitle
 * add-ons, SubtitleCat) and "Load subtitle file…". `Playback` implements it; the dev player has none.
 */
export interface SubtitleTools {
  /** Everything the session added: the stream's own, online picks and loaded files. */
  readonly addedSubs: SubtitleOption[];
  readonly moreSubs: SubtitleOption[] | null;
  readonly moreLoading: boolean;
  findMoreSubtitles(): Promise<void>;
  addSubtitle(sub: SubtitleOption): Promise<void>;
  readonly catReleases: SubtitleCatRelease[] | null;
  readonly catLoading: boolean;
  readonly catError: string | null;
  readonly catFiles: Record<string, SubtitleCatFile[] | 'loading' | { error: string }>;
  searchSubtitleCat(query?: string | null): Promise<void>;
  openCatRelease(url: string): Promise<void>;
  loadSubtitleCat(f: SubtitleCatFile): Promise<void>;
  loadSubtitleFile(path?: string): Promise<void>;
  readonly subBusy: string | null;
  readonly translate?: SubtitleTranslateTools;
}
