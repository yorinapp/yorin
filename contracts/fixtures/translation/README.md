# Translation engine: shared logic

The pure part of the translation engine (`docs/translation-engine.md`), identical in every app: iOS
(`MangaKit/TranslationCore`), Android (`yorin.core.translation` in `core/common`) and desktop
(`crates/yorin-translate`). No network, no UI and no engines here: the apps call these
functions, send what they build and hand the answers back to them. Every file below is an answer key; each app's
tests read it and must give the same results.

Common rules:

- **Whitespace** (`WS`) is exactly these characters: U+0009, U+000A, U+000B, U+000C, U+000D, U+0020, U+00A0,
  U+3000, U+FEFF. "Trim" removes them from both ends and nothing else (not the platform's own trim).
- **Lengths** are Unicode code points (an emoji counts once, `"😀".count == 1`), never UTF-16 units or bytes.
- **Line endings:** `\r\n` and lone `\r` become `\n` wherever text comes in.
- **Placeholders** are `⟦n⟧` (U+27E6, digits, U+27E7), numbered from 1 within one segment. When read back, WS
  inside the brackets is allowed (`⟦ 1 ⟧`).
- Floating-point results (manga) are compared with a tolerance of `1e-9`. Strings compare exactly.
- Nothing here holds a key. Requests use the literal `KEY` where an app puts the user's key.

## Languages (`languages.json`)

`code` is what Yorin stores (settings, cache keys); `name` is the English name used in the LLM prompt; `google` is
the code sent to the free Google endpoint; `deeplSource`/`deeplTarget` are DeepL's codes (`null` = DeepL doesn't
offer it, so the app greys DeepL out for that language); `rtl` marks right-to-left scripts. `promptName`, when
present, is the name used in the LLM prompt instead of `name`; `script`, when present, means the engines' output is
written in that script by Yorin (see "Serbian (Latin)" below). "Detect" is `auto` (Google `auto`, no DeepL
`source_lang`, prompt name `the source language`). Every app carries the table in code and its tests compare it with
this file.

`appTarget(locale)`, the default target (the app language): trim, `_` becomes `-`; empty gives `en`; a code that
equals a table code case-insensitively gives that code; Chinese (`zh…`) gives `zh-Hant` when a subtag is `hant`,
`tw`, `hk` or `mo`, else `zh-Hans`; Serbian (`sr…`) gives `sr-Latn` when a subtag is `latn`, else `sr`; otherwise
the first subtag, after the aliases `iw`→`he`, `tl`→`fil`, `no`/`nn`→`nb`, `in`→`id`, if it is a table code; else
`en`.

## Serbian (Latin) (`serbian-latin.json`)

`sr` is Serbian in Cyrillic, as every engine writes it. `sr-Latn` ("Serbian (Latin)", `script: "Latn"`) is the same
language in Gaj's Latin alphabet: Google gets `sr` (DeepL has no Serbian), the LLM prompt names it
`Serbian (Latin script)` (`promptName`), and whatever any engine returns, on-device ones included, goes through
`serbianLatin` before it is shown, cached or written. On-device engines without Serbian treat `sr-Latn` exactly as
`sr` (not offered). The cache key uses the target code `sr-Latn`, so it never shares entries with `sr`.

`serbianLatin(text)`: each of the 30 Serbian Cyrillic letters becomes its Latin letter, upper and lower case
(А A, Б B, В V, Г G, Д D, Ђ Đ, Е E, Ж Ž, З Z, И I, Ј J, К K, Л L, Љ Lj, М M, Н N, Њ Nj, О O, П P, Р R, С S, Т T,
Ћ Ć, У U, Ф F, Х H, Ц C, Ч Č, Џ Dž, Ш Š), written precomposed (NFC: `Ž` is U+017D, `Dž` is `D` + U+017E, never the
one-character `ǅ`). Every other character, other Cyrillic letters (`ъ`, `ы`, `я`…) included, stays as it is, so Latin
text comes back unchanged. Upper-case `Љ`, `Њ`, `Џ` become `LJ`, `NJ`, `DŽ` when the next character is upper case,
or when the next character is not a cased letter (or there is none) and the previous one is upper case; otherwise
`Lj`, `Nj`, `Dž` (`ЉУБАВ` → `LJUBAV`, `ПРИЈАТЕЉ` → `PRIJATELJ`, `Љубав` → `Ljubav`, `Љ` → `Lj`). A character is
upper case when lower-casing it changes it, and cased when lower- or upper-casing it changes it; neighbours are the
original text's code points.

`scriptOutput(text, target)`: `serbianLatin(text)` when the target's `script` is `Latn`, else `text` unchanged. The
apps call it on every text an engine returns, before it is cached or shown (before or after `restore`: placeholders
and tags hold no Cyrillic, so both give the same result).

## Segments (`segment.json`)

A segment is the text a translator sees: `{text, prefix, suffix, tags}`. `protect(raw, format)` builds it from one
cue or block; `restore(segment, translated, format)` puts a translation back. Formats: `srt`, `vtt`, `ass` (also
SSA), `html` (novel blocks), `plain` (manga balloons).

`protect`:
1. Tokenise `raw` left to right into text characters, tags and line breaks:
   - `srt`/`vtt`: a tag is `<` + (ASCII letter, `/` or ASCII digit) + any characters other than `<`, `>` and `\n` +
     `>` (so `<i>`, `</font>`, `<v Roger>`, `<c.yellow>`, `<00:00:04.000>`, but not `<3` or `2 < 3`), or `{\` + any
     characters other than `{`, `}`, `\n` + `}` (`{\an8}`). A line break is `\n`. Entities (`&amp;`) stay text.
   - `ass`: a tag is `{` … the next `}` (no `{` in between), `\n` (soft break) or `\h` (hard space); `\N` is a line
     break; a real `\n` is a line break too.
   - `html`: first remove every `<rt…>…</rt>` and `<rp…>…</rp>` element with its content (`<rt` followed by `>`,
     space, tab, newline or `/`; up to the next `</rt>`, case-insensitive) and every `<ruby…>`/`</ruby>` tag. Then
     `<br>`, `<br/>`, `<br />` (any case) is a line break; any other `<` … `>` with no `<` inside is a tag. The
     entities `&amp; &lt; &gt; &quot; &#39; &apos; &nbsp;` are one text character each (`&`, `<`, `>`, `"`, `'`,
     `'`, U+00A0) whose raw form is the entity; a raw `\n` is a space.
   - `plain`: `\n` is a line break; everything else is text.
2. `ass` only: if any `{…}` tag contains `\p` followed by a digit 1–9 (a drawing), the segment is
   `{text: "", prefix: raw, suffix: "", tags: []}`.
3. `prefix` is the raw form of the leading run of tags, line breaks and WS characters; `suffix` the same at the end.
4. In between, text characters are copied (entities decoded), line breaks become `\n`, and each run of adjacent tags
   becomes one placeholder whose tag is the run's raw text: `<b><i>` is one `⟦n⟧`.
5. If nothing is left in between, the segment is `{text: "", prefix: prefix + suffix, suffix: "", tags: []}`.
   A segment with empty `text` is never sent; it restores to `prefix + suffix`, which is the raw text.

`restore`:
1. Empty `segment.text`: return `prefix + suffix`.
2. Normalise line endings, trim, then drop every line that is empty after trimming (a blank line would end an SRT
   cue). If nothing is left, use `segment.text` (the original).
3. Find placeholders. If every id 1…`tags.count` occurs at least once, each id's first occurrence becomes its tag;
   later occurrences and unknown ids are dropped. If any id is missing, every placeholder is dropped (no inner tags
   are put back, so an opening tag never ends up unclosed); prefix and suffix are always kept.
4. Text between placeholders: `html` escapes `&`→`&amp;`, `<`→`&lt;`, `>`→`&gt;`, U+00A0→`&nbsp;`; then `\n` becomes
   the format's break (`breaks`: `\n`, `\N` for `ass`, `<br>` for `html`).
5. Return `prefix + middle + suffix`.

`restore(protect(raw), protect(raw).text)` gives `raw` back (`roundTrip` in each `protect` case); `html` loses only
`rt`/`rp` and spells entities the canonical way.

### Subtitle files (`files`)

`parseSubtitleFile(text, format)` then `cues` (raw cue texts, in order) and `write(texts)` (one per cue):
- Before parsing: drop a leading U+FEFF, normalise line endings.
- `srt`/`vtt`: split into blocks at lines that are empty after trimming (several blank lines are one separator). A
  block with a line containing `-->` is a cue: its head is every line up to and including the first such line (index
  line, identifier, timing line and its settings, all kept verbatim), its text the remaining lines joined with
  `\n` (maybe empty). Other blocks (`WEBVTT` header, `NOTE`, `STYLE`) are kept verbatim. Writing joins each block's
  lines with `\n` (a cue's head lines, then its text lines if the text isn't empty), blocks with `\n\n`, and ends with
  one `\n`. Timings are never parsed or rewritten.
- `ass`/`ssa`: line by line. A line starting with `[` (after trim) sets the section (lower-cased). In `[events]`, a
  `Format:` line sets the field count (commas + 1, default 10). A line starting with `Dialogue:` in `[events]` is a
  cue: the head is everything up to and including the (field count − 1)th comma, the text is the rest (so commas in
  the text stay). `Comment:` lines and everything else are kept verbatim. Writing puts head + text back and joins all
  lines with `\n` (a final newline stays as it was).
- Output keeps the input's format (an SRT stays SRT, an ASS keeps its styles). `identityOutput` is `write` with the
  untranslated cues; `output` applies `translations` (cue index → translated segment text, others untouched) through
  `restore`.

## Batches (`batch.json`)

`batch(segments, options)`: segments are `{id, text}` (text already protected). Segments whose text is empty after
trimming are skipped (not sent); they come back untouched. Walk the rest in order; a segment's cost is its length,
plus `separatorCost` if the batch already has one. Start a new batch before a segment when the current batch is not
empty and adding it would go over `maxChars` or over `maxSegments`. A segment longer than `maxChars` therefore gets
a batch of its own (never split). Each batch: `ids`, `chars` (its total cost) and `contextIds`, the ids of the
`contextLines` sent segments just before its first one (fewer at the start; none when `contextLines` is 0).

Presets: `online` (Google: 4500 chars, 100 segments, no context, separator cost 5 = `\n|||\n`), `llm` (6000 chars,
40 segments, 3 context lines) and `deepl` (4500 chars, 50 segments, no context). `assemble(segments, translated)`
gives one text per segment: the translation for its id if there is one, else its own text.

A failed batch is retried once; after that the rest stays in the original language (spec, Behaviour 6).

## LLM prompt and reply (`llm.json`)

Every app sends identical text. `systemPrompt(kind, source, target)` is `systemTemplate` with `{kind}` replaced by
`kinds[kind]` (`subtitles`, `book`, `manga`), `{source}` by the source language's `promptName` or else `name` (or
`autoSourceName` for `auto`) and every `{target}` by the target's `promptName` or else `name`.

`userMessage(texts, context)` is one line of JSON built by hand (never a platform encoder, whose escaping differs):
`{"context":[…],"t":[{"id":1,"text":…},…]}`, `"context"` left out when empty, ids 1…n in batch order. Strings
escape `"` as `\"`, `\` as `\\`, newline `\n`, carriage return `\r`, tab `\t`, other characters below U+0020 as
`\u00xx` (lower-case hex); everything else, `/` and non-ASCII included, is written as is.

`parseLLMReply(reply, count)`:
1. For each `{` in the reply, in order: find its matching `}` (count braces outside JSON strings, honouring `\`
   escapes inside strings); if that slice parses as a JSON object with an array `"t"`, use it. Code fences, prose
   before and after, and an earlier unrelated object are skipped this way. None found: `invalidJson`.
2. Every entry must be an object with a string `"text"` and an `"id"` that is an integer, a float with no fraction
   (`1.0`) or a string of ASCII digits (`"1"`); `true`/`false` or anything else: `invalidJson`.
3. Then, in this order: a repeated id is `duplicateId`; an id outside 1…count is `unknownId`; fewer entries than
   count is `missingId`. Otherwise the texts are returned in id order (the reply's order doesn't matter).

Any error fails the whole batch. The app passes each text to `restore`.

## Google free (`google-free.json`)

`googleRequest(texts, sl, tl)` with Google codes (`languages.json`, `auto` for Detect): `POST` to `urlTemplate`
(`sl`/`tl` percent-encoded), content type `application/x-www-form-urlencoded;charset=UTF-8`, body `q=` + the texts
joined with `separator` (`\n|||\n`), percent-encoded: UTF-8 bytes, `A–Z a–z 0–9 - . _ ~` kept, every other byte
`%XX` upper-case (a space is `%20`, never `+`). The same URL with `&q=…` appended works as a GET for short texts;
the apps use POST so a 4,500-character batch of CJK text never makes an over-long URL.

`googleParse(body, count)`: the body is JSON; not JSON, or not an array whose first element is an array:
`invalidResponse`. Concatenate the first element (a string) of every chunk in `data[0]`, skipping chunks whose
first element isn't a string; normalise line endings; `splitSeparated`. A part count other than `count` is
`separatorMismatch` (the app then retries that batch one segment per request). `detected` is `data[2]` when it is a
string.

`splitSeparated(text)`: a separator is three `|` with only WS between them (Google sometimes writes `| | |`); a
fourth `|` stays in the next part. Each part is trimmed. `a || b` is one part.

The `recorded-sample` body has the endpoint's shape: sentence chunks `[translated, original, null, null, n, …]`, a
transliteration chunk starting with `null`, and the detected language at index 2.

## Cache key (`cache-key.json`)

`cacheKey(text, source, target, engine, model)` = lower-case hex SHA-256 of the UTF-8 bytes of
`trim(normaliseLineEndings(text))`, `source`, `target`, `engine` and `model` joined with U+001F. `text` is the
protected segment text; `source` is `auto` for Detect; `engine` is the provider id (`google`, `openai`, `deepl`,
…) or the on-device engine (`apple`, `mlkit`, `bergamot`, or a local model id); `model` is `""` when there is none.

## Books (`books.json`)

Blocks are the shared reader's (`shared/novel-reader`, `sanitize.ts`): `{index, tag, text, html}`. `bookSegments`
gives one entry per block: `img`, `hr` and blocks whose `text` is empty after trimming are `{index, skip: true}`;
the rest are `{index, skip: false}` plus `protect(html, "html")` (a block whose protected text is empty is skipped
too). `restore` (format `html`) gives the translated block HTML (`restore` cases).

`aheadWindow(blocks, position, done, k)`: the translatable blocks (not skipped) with index ≥ `position`, the first
`1 + k` of them (the current paragraph and `k` ahead; `k` is the setting, 3 by default), minus those already in
`done`. The app calls it when the reading position changes and translates what it returns, in order.

## Manga and comics (`manga.json`)

Pure layout only; OCR and drawing are per platform.

`balloons(page, mode, minConfidence = 0.5, gapFactor = 1.0)`. A page is `{width, height}` in pixels and `lines`:
OCR line boxes `{x, y, w, h}` normalised to 0…1 (origin top left) with `text` and `confidence` 0…1.
1. Drop lines with `confidence < minConfidence` or text empty after trimming. Line indices in the output are those
   of the input array.
2. Work in pixels (x·width, y·height). A line's thickness is `min(wPx, hPx)`. Two lines are in the same balloon
   when the horizontal gap `max(0, max(left) − min(right))` and the vertical gap (same, with tops and bottoms) are
   both ≤ `gapFactor × min(thickness a, thickness b)`. Balloons are the connected groups (transitive).
3. A balloon is vertical when more than half of its lines are taller than wide (pixels). Vertical lines are read by
   centre x descending (columns right to left), then y ascending, then input index; horizontal lines by y ascending,
   then centre x ascending, then input index. Texts (trimmed) are joined with a space, or with nothing when the
   character before and the one after are both CJK (U+3000–30FF, U+3400–4DBF, U+4E00–9FFF, U+FF00–FFEF).
4. A balloon's rect is the union of its lines (normalised).
5. Reading order: `webtoon` sorts by y ascending, then centre x ascending. `manga` and `comic` first sort by y
   (then centre x) and cut rows: a balloon joins the current row when its y is less than the row's first balloon's
   y + h/2, otherwise it starts a new row; inside a row `manga` reads by centre x descending (right to left),
   `comic` ascending. Ids are 1… in reading order.

The balloon texts are then segments (format `plain`, kind `manga`), so the LLM gets the neighbouring balloons as
context.

`fitText({width, height, text, charWidthRatio, lineHeight, padding, minSize, maxSize})` letters a translation into
a balloon (pixels): inner size = width·(1 − 2·padding) × height·(1 − 2·padding). For each integer size from
`maxSize` down to `minSize`: `maxChars = floor(innerWidth / (size · charWidthRatio) + 1e-9)` (skip the size when it
is below 1); wrap; it fits when `lines · size · lineHeight ≤ innerHeight + 1e-9`. The first size that fits wins.
If none fits: `minSize`, wrapped at `max(1, maxChars)`, `overflow: true`. `rtl` is true when the text has any
character in U+0590–08FF, U+FB1D–FDFF or U+FE70–FEFE (the app then shapes and lays out right to left).

Wrapping: split at `\n` into paragraphs (empty ones after trimming are dropped). A paragraph with a space is split
into words at spaces (empty words dropped) and filled greedily (words joined by one space while the line stays
≤ `maxChars`); a paragraph without spaces (CJK) is one word. A word longer than `maxChars` ends the current line and
is cut into `maxChars` pieces; its last piece starts the next line.

## Providers (`providers.json`)

The presets: `id`, display `name`, `mode` (`online` or `key`), `family` (`google-free`, `openai-chat`,
`anthropic-messages`, `gemini`, `deepl`), default `baseUrl` (editable only where `baseUrlEditable`: Ollama, LM
Studio, Other), `key` (`required`, `optional`, `none`), `defaultModel` (`""` = the user picks), `modelsPath` (GET
on the base URL lists models), `jsonMode`, `freeTier`, `keyUrl` (where a user gets a key) and `batch` (the preset).

`llmRequest(provider, baseUrl, model, key, system, user)`: base URL = the given one when the preset allows editing
and it isn't empty, else the preset's, without trailing `/`; model = the given one or `defaultModel`.
- `openai-chat`: `POST {base}/chat/completions`, `Authorization: Bearer KEY` only when there is a key,
  `{"model", "messages":[system, user]}` plus `"response_format":{"type":"json_object"}` when `jsonMode`.
- `anthropic-messages`: `POST {base}/messages`, `x-api-key`, `anthropic-version: 2023-06-01`,
  `{"model","max_tokens":8192,"temperature":0,"system","messages":[user]}`.
- `gemini`: `POST {base}/models/{model}:generateContent`, `x-goog-api-key`, `systemInstruction`, `contents`,
  `generationConfig {"temperature":0,"responseMimeType":"application/json"}`.

Bodies compare as JSON values (key order free). `deeplRequest(key, texts, source, target)`: base
`deeplFreeBaseUrl` when the key ends with `:fx`, else the preset's; `POST /v2/translate`,
`Authorization: DeepL-Auth-Key KEY`, `{"text":[…],"target_lang":deeplTarget,"source_lang":deeplSource}` (no
`source_lang` for `auto`).

`extractReply(family, response)`: `openai-chat` `choices[0].message.content`; `anthropic-messages` the `text` of
every `content` item of type `text`, concatenated; `gemini` the `text` of every part of
`candidates[0].content.parts`, concatenated; `deepl` the list of `translations[].text`. Missing: `null` (the app
shows the provider's error message from the body and HTTP status).

## Backup (`backup-keys.json`)

Translation settings travel as `translation.*` keys in `ShioriExtras` (7700) field 5, like the `novels.*` keys
(`docs/media-backup-format.md`, "Translation settings"); all four apps write and read the same keys (desktop too,
not as `desktop.*`). No new protobuf field. API keys, the cache, downloaded models and translated subtitle files
are never backed up, and nothing here is synced.

`normalizeSetting(key, value, current)`: an unknown key is skipped (`skip: true`); a value of the wrong type keeps
`current`; strings are trimmed; enums and language codes must be in their list (`translation.target` also takes
`""`, `translation.source` also `auto`, `translation.provider` any provider with mode `key`); `baseUrl` must be
empty or start with `http://` or `https://` (case-insensitive) and be at most 500 code points; `model` and
`deviceModel` at most 200, `manga.font` at most 100; integers clamp to their range; doubles clamp, then snap to
`min + round(steps)·step` with half up.
