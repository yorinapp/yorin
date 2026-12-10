/**
 * The reader settings model (keys, ranges, steps, defaults, `normalizeSettings`, profiles, contrast) is the shared
 * reader's own (`shared/novel-reader/src/settings.ts`), so the desktop and the reader can never disagree. The golden
 * cases in `contracts/fixtures/novels/reader/settings-cases.json` run against it here too (`prefs.test.ts`).
 */
export * from '../../../../../shared/novel-reader/src/settings';
