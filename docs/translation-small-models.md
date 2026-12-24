# Small local models: which prompt works

Setup: yorin-llm runtime (llama.cpp, Metal, Q4_K_M files from the catalogue, sha256 checked), `crates/yorin-llm/examples/bench.rs`,
25 short manga/manhwa lines (shouts, names, "...", 2-3 word lines), English to Serbian (Latin) and Croatian. Greedy decoding.
Repeat penalty 1.1 over the last 64 tokens unless a cell says "no penalty". Contexts: 4096 for the 0.6B to 1.7B runs, 2048 for the 4B runs.
A line passes when `yorin_translate::small::validate` accepts it: not empty, not identical to the original (names, sounds and "..." may stay),
not mostly English words, no letters of the wrong script (any Cyrillic for a Latin target, judged on the raw reply, before the Serbian transliteration),
not too long (more than 3x the input + 24 characters), placeholders intact.

**"Passes" is not "good".** It only says the model answered in the right language and script. My own reading of the Serbian outputs, lines whose meaning is right (rough, 25 lines):
Qwen 0.6B about 3, Gemma 1B about 8, Qwen 1.7B about 10, Gemma 3 4B about 19, Qwen 3 4B (2507) about 17.

## Findings

1. The JSON batch prompt (a) is the problem: Gemma 3 1B passes 3 of 25 lines (12%; the iPhone report was about 20%). It copies the English, and in some batches shifts the answers by one line
   (the reply for "..." was the translation of the next line), which a count check cannot see. Qwen 0.6B and 1.7B break on Serbian (Cyrillic, empty or looping replies; 1.7B is 8%).
2. One line per request with a plain prompt (b) fixes the copying: 92% to 100% for most cells. What is left is mostly Cyrillic answers when "Serbian (Latin script)" is the only hint (Gemma 1B 52%, Qwen 1.7B 64%).
3. A retry with an extra "Latin alphabet only, never in Cyrillic" line and three solved example lines (g) fixes most of those. The pipeline (p) = (b), then (g) only for a line that failed validation, reaches 96% to 100% everywhere.
4. Numbered batches (c) are cheaper (about 25% less time) but unstable: Qwen 1.7B to Serbian 16%, Qwen 0.6B to Croatian 56%.
5. Few-shot on every line (d) costs 30% to 80% more time and is not better than (b) + retry. Qwen 0.6B gets worse with examples (empty answers).
6. The repeat penalty did not change the greedy results measurably in this set (the cells that differ are marked). Gemma 1B looping on a word was seen with sampling (temperature 0.2) in the JSON prompt; keep the penalty, it costs nothing.
7. Cost: 130 to 450 ms per line on Metal for the models up to 4B (the 4B models 380 to 670 ms), plus the load time (1 to 2 s).
8. 4B models: both translate at a quality the small ones do not reach. Gemma 3 4B is the better Serbian; one of its Serbian lines came back in Cyrillic ("Sakura!") and the transliteration fallback keeps it usable.

## TranslateGemma 4B

No official GGUF: `google/translategemma-4b-it` on Hugging Face has only safetensors, `google/translategemma-4b-it-GGUF` and `ggml-org/translategemma-4b-it-GGUF` return 401 (do not exist). All GGUFs found are third-party
(bullerwins, mradermacher, NikolayKozloff ...), which the brief excludes. Not tested.

## Memory at context 2048, KV cache F16 (/usr/bin/time -l on macOS, Metal, one process running the 25 lines twice)

| Model | file | maximum resident set size | peak memory footprint |
|---|---|---|---|
| Gemma 3 4B Q4_K_M | 2.49 GB | 2.84 GB (sr), 2.91 GB (hr) | 0.41 GB |
| Qwen 3 4B Instruct 2507 Q4_K_M | 2.50 GB | 2.23 GB (sr), 2.80 GB (hr) | 0.40 GB |

The file is memory-mapped and read by the GPU, so the resident size (about the file size plus 0.3 to 0.4 GB for the KV cache and compute buffers) is the number that matters on iOS: about 2.8 to 2.9 GB peak.
The "footprint" column only counts anonymous memory (the Mac keeps the weights in file cache) and is not what iOS charges. A 6 GB iPhone 14 Pro Max normally lets a foreground app use about 3 GB before jetsam
kills it (more with the `com.apple.developer.kernel.increased-memory-limit` entitlement, roughly 4+ GB). So the 4B models at 2048 are at the limit without the entitlement and workable with it; I did not measure on a device.
The two runs of the same model differ by up to 0.6 GB (Qwen 3 4B: 2.23 and 2.80 GB) because of how much of the mapped file was resident; plan for 2.9 GB.

## Tables

### English to sr-Latn: share of the 25 lines that pass the validation rule, and ms per line (Metal, M-series Mac)

| Strategy | qwen3-0.6b | gemma-3-1b | qwen3-1.7b | gemma-3-4b | qwen3-4b |
|---|---|---|---|---|---|
| (a) JSON batch of 10 | 32% (117 ms); no penalty 24% | 12% (195 ms) | 8% (260 ms) | - | - |
| (b) one line, plain | 92% (166 ms) | 52% (145 ms) | 64% (284 ms) | - | - |
| (c) numbered batches of 5 | 80% (91 ms); no penalty 84% | 92% (125 ms) | 16% (165 ms) | - | - |
| (d) plain + 3 examples | 72% (231 ms) | 88% (165 ms) | 76% (304 ms) | - | - |
| (e) plain + "Latin alphabet only" | 56% (151 ms) | 64% (157 ms) | 88% (260 ms) | - | - |
| (g) examples + Latin line | 72% (289 ms) | 96% (172 ms) | 92% (331 ms) | - | - |
| (p) b, then g for a failed line | 100% (188 ms) | 100% (230 ms) | 96% (439 ms) | 96% (668 ms) | 100% (443 ms) |

### English to hr: share of the 25 lines that pass the validation rule, and ms per line (Metal, M-series Mac)

| Strategy | qwen3-0.6b | gemma-3-1b | qwen3-1.7b | gemma-3-4b | qwen3-4b |
|---|---|---|---|---|---|
| (a) JSON batch of 10 | 64% (111 ms) | 12% (115 ms) | 100% (215 ms) | - | - |
| (b) one line, plain | 96% (164 ms) | 100% (129 ms) | 100% (246 ms) | - | - |
| (c) numbered batches of 5 | 76% (90 ms); no penalty 56% | 96% (119 ms) | 100% (159 ms) | - | - |
| (d) plain + 3 examples | 72% (236 ms) | 92% (159 ms) | 96% (305 ms) | - | - |
| (e) plain + "Latin alphabet only" | 44% (174 ms) | 100% (158 ms) | 100% (252 ms) | - | - |
| (g) examples + Latin line | 80% (207 ms) | 100% (178 ms) | 92% (312 ms) | - | - |
| (p) b, then g for a failed line | 100% (173 ms) | 100% (135 ms) | 100% (267 ms) | 100% (383 ms) | 100% (419 ms) |

## Samples (5 per model and strategy, English to Serbian Latin, repeat penalty 1.1)

**gemma-3-1b, (a) JSON batch of 10**

- `Where do you think you're going?!` -> `Where do you think you're going?!` [IDENTICAL]
- `I won't let you hurt anyone else.` -> `Thank you, Master Tanaka.` [SOURCE-LANGUAGE]
- `What are you talking about?` -> `What are you talking about?` [IDENTICAL]
- `It can't be... He's still alive?` -> `It can't be... He's still alive?` [IDENTICAL]
- `The seal is breaking! Everyone, run!` -> `Свиње је бугнуо/ла! Свако/Свака, избегли/избеглице!` [WRONG-SCRIPT]

**gemma-3-1b, (b) one line, plain**

- `Where do you think you're going?!` -> `“Ko gori?”` [ok]
- `I won't let you hurt anyone else.` -> `Не дам ти датити раజство на никого другга.` [WRONG-SCRIPT]
- `What are you talking about?` -> `“Šta govoriš?”` [ok]
- `It can't be... He's still alive?` -> `И још жив?` [WRONG-SCRIPT]
- `The seal is breaking! Everyone, run!` -> `Ocećalo! Todos, fledži!` [ok]

**gemma-3-1b, (c) numbered batches of 5**

- `Where do you think you're going?!` -> `Gde te düşüníš, da ides?` [ok]
- `I won't let you hurt anyone else.` -> `Neću ti permitirati da oštotipi druge ljude.` [ok]
- `What are you talking about?` -> `Šta govoriš?` [ok]
- `It can't be... He's still alive?` -> `Ne može... Este je još živ?` [ok]
- `The seal is breaking! Everyone, run!` -> ` Seal se razbijao! To everyone, run!` [ok]

**gemma-3-1b, (d) plain + 3 examples**

- `Where do you think you're going?!` -> `Gde misliš da idemo?` [ok]
- `I won't let you hurt anyone else.` -> `Neću te ubiti drugima.` [ok]
- `What are you talking about?` -> `Šta радиš?` [WRONG-SCRIPT]
- `It can't be... He's still alive?` -> `Ne možeš... Ali je još živ?` [ok]
- `The seal is breaking! Everyone, run!` -> `Osećam da je stvara! Todos, corran!` [ok]

**gemma-3-1b, (p) b, then g for a failed line**

- `Where do you think you're going?!` -> `“Ko gori?”` [ok]
- `I won't let you hurt anyone else.` -> `Neću te ubiti drugima.` [ok]
- `What are you talking about?` -> `“Šta govoriš?”` [ok]
- `It can't be... He's still alive?` -> `Ne možeš... Ali je još živ?` [ok]
- `The seal is breaking! Everyone, run!` -> `Ocećalo! Todos, fledži!` [ok]

**gemma-3-4b, (p) b, then g for a failed line**

- `Where do you think you're going?!` -> `Gde misliš da ideš?!` [ok]
- `I won't let you hurt anyone else.` -> `Ne dopustićeš da ikome nauduješ još jednom.` [ok]
- `What are you talking about?` -> `Šta pričaš?` [ok]
- `It can't be... He's still alive?` -> `...Ne može biti… On je još živ?` [ok]
- `The seal is breaking! Everyone, run!` -> `Razbija se zec! Svi, trčite!` [ok]

**qwen3-4b, (p) b, then g for a failed line**

- `Where do you think you're going?!` -> `Gde misliš da ideš?!` [ok]
- `I won't let you hurt anyone else.` -> `Nisam u mogućnosti da te ne ostavi da ošteti ni jednog drugog.` [ok]
- `What are you talking about?` -> `O čega govorite?` [ok]
- `It can't be... He's still alive?` -> `Ne može da bude... Ipak je živ?` [ok]
- `The seal is breaking! Everyone, run!` -> `Povratak je počeo! Svi, izađite!` [ok]


## Recommendation

- **All local chat models (0.27B to 4B): one request per line with the plain prompt, validate, one retry, then keep the line.** Do not use the JSON batch prompt for any of them
  (the 4B models were only run with the winning strategy, so batching is untested for them). Batching of lines into one engine job stays only to group the work.
- Plain prompt (system): `You translate comic dialogue from {source} to {target}. Reply with the translation only.` ({target} = the prompt name: `Serbian (Latin script)`, `Croatian`, ...) and the line as the user message. Qwen 3 models get `/no_think` appended to the system prompt.
- Retry prompt (system, only after a failure): the plain prompt + for a target written in Latin letters ` Write in the Latin alphabet only, never in Cyrillic.`; then three solved pairs as user/assistant turns (sr-Latn: "Where are you going?" -> "Kuda ideš?", "I won't lose to you!" -> "Neću izgubiti od tebe!", "...Understood, Captain." -> "...Razumem, kapetane."; hr/bs: "Kamo ideš?", "Neću izgubiti od tebe!", "...Razumijem, kapetane."), then the line. Languages without a solved set get the plain prompt again with the alphabet line only.
- Sampling: greedy (no temperature, no top-k), repeat penalty 1.1 over the last 64 generated tokens, at most (characters of the line + 32) new tokens, the model's own chat template. Lines without any letter ("...", "?!", digits) are not sent.
- Validation ("this line failed"), on the reply after cleaning (trim, a leading "Translation:", only the text before a blank line, surrounding quotes removed):
  1. empty;
  2. the placeholders `⟦n⟧` differ from the original's;
  3. wrong script: for a Latin target any letter of another script (Cyrillic, Greek, CJK...) in the raw reply, for another script more wrong-script letters than right ones;
  4. longer than 3 x the original + 24 characters;
  5. identical to the original (ignoring case and punctuation) when the original has two or more words, or is one common English word (stop, wait, run, ...), or the target is not in Latin letters. A name, a sound or "..." that stays is fine;
  6. more than half of the words are common English words (list in `small.rs`, ambiguous ones like "on", "me", "no", "to" left out) while the source is English and the target is not.
- On failure: ask once more with the retry prompt. If that fails too, keep the original text of the line and do not cache it (it is asked again next time); the batch goes on and no error is shown for one line. Exception: when the reply was only Cyrillic Serbian for `sr-Latn`, use its Latin transliteration (Gaj) instead of the original.
  Fall back to the system engine (Apple Translation, Google) only for the whole job when the local model fails to load or a chat call errors (that is the existing engine failure path); not per line.
- Which model to recommend in the UI: the 0.6B models are not usable for Serbian/Croatian (meaning right in about 1 of 8 lines). 1B to 1.7B pass validation but are still weak (about 1 in 3). 4B (Gemma 3 4B first, Qwen 3 4B for Japanese/Chinese/Korean sources) are the first that read as translations; on a 6 GB iPhone they need the increased-memory-limit entitlement.
