// On-device AI models for translation (llama.cpp, GGUF). Contract: contracts/fixtures/translation/device-models.json;
// test/domain/translation/device_models_test.dart checks this table equals it.

class DeviceModel {
  const DeviceModel({
    required this.id,
    required this.name,
    required this.blurb,
    required this.url,
    required this.bytes,
    required this.sha256,
    required this.licence,
    required this.minMemoryGB,
    required this.context,
    required this.noThink,
  });

  final String id;
  final String name;
  final String blurb;
  final String url;
  final int bytes;
  final String sha256;
  final String licence;
  final int minMemoryGB;
  final int context;

  /// Qwen 3: thinking off (`/no_think` in the system prompt, `<think>` blocks stripped).
  final bool noThink;

  /// The logo tile's letter ("G", "Q").
  String get letter => name.substring(0, 1);

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'blurb': blurb,
    'url': url,
    'bytes': bytes,
    'sha256': sha256,
    'licence': licence,
    'minMemoryGB': minMemoryGB,
    'context': context,
    'noThink': noThink,
  };
}

/// Smallest first, as in the fixture.
const deviceModels = <DeviceModel>[
  DeviceModel(
    id: 'gemma-3-1b',
    name: 'Gemma 3 · 1B',
    blurb: 'Fast but rough; short lines',
    url: 'https://huggingface.co/ggml-org/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf',
    bytes: 806058240,
    sha256: '8ccc5cd1f1b3602548715ae25a66ed73fd5dc68a210412eea643eb20eb75a135',
    licence: 'Gemma Terms of Use',
    minMemoryGB: 4,
    context: 4096,
    noThink: false,
  ),
  DeviceModel(
    id: 'qwen3-1.7b',
    name: 'Qwen 3 · 1.7B',
    blurb: 'Fast but rough; better for Japanese, Chinese and Korean',
    url: 'https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf',
    bytes: 1107409472,
    sha256: 'b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897',
    licence: 'Apache-2.0',
    minMemoryGB: 6,
    context: 4096,
    noThink: true,
  ),
  DeviceModel(
    id: 'gemma-3-4b',
    name: 'Gemma 3 · 4B',
    blurb: 'Best offline quality, most languages',
    url: 'https://huggingface.co/ggml-org/gemma-3-4b-it-GGUF/resolve/main/gemma-3-4b-it-Q4_K_M.gguf',
    bytes: 2489757856,
    sha256: '882e8d2db44dc554fb0ea5077cb7e4bc49e7342a1f0da57901c0802ea21a0863',
    licence: 'Gemma Terms of Use',
    minMemoryGB: 6,
    context: 4096,
    noThink: false,
  ),
  DeviceModel(
    id: 'qwen3-4b',
    name: 'Qwen 3 · 4B',
    blurb: 'Very good offline quality; strong for Japanese, Chinese and Korean',
    url: 'https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf',
    bytes: 2497281120,
    sha256: '3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597',
    licence: 'Apache-2.0',
    minMemoryGB: 6,
    context: 4096,
    noThink: false,
  ),
];

DeviceModel? deviceModel(String id) {
  for (final m in deviceModels) {
    if (m.id == id) return m;
  }
  return null;
}

/// The 4B models, which iOS runs only with 8 GB or more.
const _iosNeeds8GB = {'gemma-3-4b', 'qwen3-4b'};

/// The memory a model needs on this platform. iOS: the app has no increased-memory-limit entitlement, so a 4B model
/// on a 6 GB iPhone would be killed; it needs 8 GB there. Android keeps the catalogue's minimum.
int deviceModelMinMemoryGB(DeviceModel m, {required bool ios}) =>
    ios && _iosNeeds8GB.contains(m.id) && m.minMemoryGB < 8 ? 8 : m.minMemoryGB;

/// The context a model is loaded with: 2048 tokens at most on iOS (for the same memory limit), the catalogue's on
/// Android.
int deviceModelContextTokens(DeviceModel m, {required bool ios}) => ios && m.context > 2048 ? 2048 : m.context;

/// The system prompt for a local model: the AI-key prompt, plus `/no_think` for models that think by default.
String deviceModelSystemPrompt(DeviceModel m, String prompt) => m.noThink ? '$prompt\n/no_think' : prompt;

final _think = RegExp(r'<think>[\s\S]*?(</think>|$)');

/// The reply without `<think>…</think>` blocks (an unclosed one runs to the end).
String stripThinking(String reply) => reply.replaceAll(_think, '').trim();
