# Translation engine

One engine in every app that translates text from one language into another, with three ways to do it: **Online**
(free, Google), **On device** (a model on the phone or computer, nothing leaves it) and **My AI key** (the user's own
ChatGPT, Claude, Gemini, DeepL or any OpenAI-compatible service). Subtitles use it first, then manga and comics, then books,
so people can read and watch what isn't available in their language. Status: plan, waiting for approval.

## Behaviour

1. **One request shape.** The engine takes a list of text segments, a source language (or "Detect") and a target
   language, and returns the same number of segments in the same order. Each use (subtitles, books, pictures) only
   turns its content into segments and puts the results back.
2. **Modes.**
   - *Online:* Google's free web endpoint, batched (about 4,500 characters per request, a few requests at a time). The
     row says what is sent: "The text goes to Google; nothing else." No key. If it fails or is rate-limited, the
     error says so and offers On device or My AI key.
   - *On device:* the system engine where there is one: Apple Translation on iOS 18+ (languages downloaded by iOS) and
     Google ML Kit on Android (about 30 MB per language, downloaded on first use). Desktop gets Mozilla's Bergamot
     models (about 20 MB per language pair, CPU only). "Change" lists the downloaded languages and models with their
     size and a Delete button. iOS 17 has no on-device engine: the option is shown with "Needs iOS 18".
     Later, small local AI models in several sizes go in the same list (download, delete, pick by device), each
     with its size and languages.
   - *My AI key:* providers OpenAI, Anthropic (Claude), Google Gemini, DeepL, and "Other (OpenAI-compatible)" with a
     base URL (OpenRouter, Groq, DeepSeek, Ollama, LM Studio). Gemini and Groq have free tiers, so a user can
     get better-than-Google quality for free with a key from their site. The user picks the model from the provider's list or
     types it. LLM providers get a fixed prompt (translate, keep line breaks and markup tags, keep names, return JSON
     with one entry per input id), with the segments in numbered batches and the previous few lines as context.
3. **Keys** live in the Keychain, Android Keystore or the OS credential store. They are never logged, never in
   backups and never synced; the UI shows only the last 4 characters.
4. **Cache.** Every result is cached by (text hash, source, target, engine and model), so a second play or reread costs
   nothing. Users can clear the cache in Settings › Translation, which shows its size.
5. **Defaults.** Target language = the app language; source = Detect; mode = Online; nothing is translated until the
   user asks (a per-title "always translate" toggle comes later).
6. **Errors.** A failed batch is retried once. After that, the rest of the content stays in the original language
   with a banner saying "Translated up to 12:40; tap to retry". A partial result is never shown as complete.

### Subtitles (first)
- The player's subtitle menu gets **Translate…**. The sheet has From/To, Translate with, and a Translate button.
- External subtitle files (add-ons, OpenSubtitles, files you load) are parsed with the existing `SubtitleParser`,
  translated cue by cue (timings and styling tags kept), written as a new SRT, and added as a track named
  "Arabic (translated)". It is selected as soon as the first minutes are ready; the rest fills in from the current
  position.
- Embedded subtitles (inside MKV): text tracks are extracted through mpv first (desktop and iOS mpv engine). Picture
  subtitles (PGS/VobSub) are out of scope.
- Translated tracks are saved next to downloads so they play offline.

### Books (second)
The novel reader already has a block model (`shared/novel-reader`). "Translate chapter" translates the paragraphs
in order, a few ahead of the reading position, with a "Show original" toggle and a side-by-side option
(original under each paragraph).

### Manga and comics (its own plan, right after subtitles)
Text detection and OCR (Apple Vision, ML Kit text recognition, desktop ONNX), grouping into balloons, translation
with neighbouring balloons as context, then covering and re-lettering. This is the "Pictures" part of the reference
sheet: reading quality, font, colour, size, letter case, blur until ready. It needs its own design and a quality
check on real pages, so it gets a separate plan once the engine ships. What the user who asked for it (Discord
#suggest, Arabic reader) wants, to cover in that plan:
- OCR with a speed/accuracy control, better balloon detection, small text, and correct reading order (right to
  left for manga, top to bottom for webtoons).
- Lettering: font (including Arabic fonts), size, colour, weight and alignment, with a live preview on the current
  page before applying. Arabic and other right-to-left scripts need proper shaping and bidi in the lettering.
- A toggle between the original and translated page, and "Retranslate page" or "Retranslate chapter" that reuses the
  downloaded images and the OCR result.
- Speed and memory on long chapters: translate a few pages ahead of the reader, keep at most a few decoded pages in
  memory, and store results on disk.

## Layout
The Translate sheet follows the reference: From ⇄ To, a three-way "Translate with" control, one row describing the
chosen engine (with Change, or Add a key), then the content's own options. Settings › Translation holds the default
languages, the keys, on-device models and the cache. Boards on the Yorin UI canvas for iOS, Android (and TV: player
only) and desktop, "Proposed: Translation", before any UI code (YOR-15).

## Logic (pure, with fixtures in `contracts/fixtures/translation/`)
The contract and every rule are in `contracts/fixtures/translation/README.md`; each app runs the same JSON cases.
- `segment`: subtitle cues (SRT, WebVTT, ASS/SSA) and novel blocks to segments and back: tags become `⟦n⟧`
  placeholders, line breaks and timings stay; whole subtitle files are read and written back in their own format.
- `batch`: segments to batches by character limit and count, with context lines (presets for Online, LLM, DeepL).
- LLM: the fixed system prompt, the user message and `parseLLMReply` (a missing, extra or repeated id fails the
  batch); Google free request and response; provider presets, request shapes and reply extraction.
- `cacheKey`, the language table, the books "translate ahead" window, manga balloons, reading order and lettering
  fit, and the backed-up settings.

Where it lives: iOS `MangaKit/Sources/TranslationCore`, Android `core/common` package `yorin.core.translation`
and desktop `crates/yorin-translate`.

## Data, backup, sync
- No library tables. The cache is files under the app cache (not backed up).
- Settings (mode, languages, provider, model, base URL, per-use options) go in backups as `translation.*` keys in
  `ShioriExtras` field 5 (`docs/media-backup-format.md`, "Translation settings"). Keys don't.
- Not synced in this version.

## Parity
iOS, Android (TV in the player), desktop. `docs/PARITY.md` row "Translation: subtitles"; features.ts area Watching:
"Translate subtitles into your language (online, on device, or your own AI key)".

## Plan
1. Contracts: fixture cases for segment, batch and parseLLMReply (`yorin:contracts-keeper`, opus).
2. Boards: the Translate sheet and Settings › Translation (main session, `yorin:ui-ux`). User approves.
3. Engine with Online and My AI key, plus subtitle translation, on iOS (`yorin:ios-dev`, sonnet); then Android and
   desktop in parallel (`yorin:android-dev`, `yorin:desktop-dev`). Check: unit tests, fixtures, one real episode
   per platform.
4. On device: Apple Translation, ML Kit, Bergamot (one agent per platform, parallel).
5. Manga and comics: its own detailed design and test chapters first (the most requested). 6. Books.
7. Extras: downloadable AI models in several sizes, "always translate" per title, more online engines, better
   clean-up of the original text on manga pages.

## Out of scope
Picture subtitles, live translation of streams with no text track, sync of keys, manga (separate plan), a Yorin-hosted
translation service.

## Open questions
- **Order:** subtitles first? Recommended: yes. Text and timings already exist, there's no overlay, and an episode
  is only about 300 short lines.
- **Online provider:** Google's free endpoint is unofficial and can change or rate-limit. Recommended: use it with an
  honest label and good errors; add a custom LibreTranslate URL later.
- **On-device LLMs** (like the reference's "LFM 2.5 · 230M"): recommended later. System engines are smaller, faster
  and free; a local LLM is a bigger download with better context and can be an extra choice in "Change".

## Sources
- Reference: the user's screenshots of another reader's Translate sheet (Online / On device / My AI key).
- Discord #suggest (2026-12-19): manga translation wishes listed under Manga and comics; ML Kit on-device
  translation recommended.
- Apple Translation framework (iOS 18+), Google ML Kit on-device Translation, Mozilla Bergamot (Firefox Translations).
