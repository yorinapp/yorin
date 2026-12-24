import { translationApi } from './index';
import type { AiModel, KeyStatus, LanguageInfo, ProviderInfo, TranslationSettings } from './types';

/** "Detect" as the engine spells it. */
export const AUTO = 'auto';

/** Settings, languages, providers and key status, loaded once and kept for the sheet, the page and the player. */
class TranslationStore {
  settings = $state<TranslationSettings | null>(null);
  languages = $state<LanguageInfo[]>([]);
  providers = $state<ProviderInfo[]>([]);
  keys = $state<Record<string, KeyStatus>>({});
  /** The on-device AI models (names for the engine line). */
  aiModels = $state<AiModel[]>([]);
  /** The default target when the setting is empty: the app (web view) language. */
  appTarget = $state('en');
  #loading: Promise<void> | null = null;

  /** Loads everything once; safe to call from several screens. */
  load(): Promise<void> {
    this.#loading ??= (async () => {
      const [s, langs, provs] = await Promise.all([
        translationApi.settings(),
        translationApi.languages(),
        translationApi.providers(),
      ]);
      this.settings = s;
      this.languages = langs;
      this.providers = provs;
      this.appTarget = await translationApi.appTarget(
        typeof navigator === 'undefined' ? 'en' : navigator.language,
      );
      await Promise.all(provs.map((p) => this.refreshKey(p.id)));
      this.aiModels = await translationApi.aiModels().catch(() => []);
      void translationApi.onSettingsChanged(async () => (this.settings = await translationApi.settings()));
    })();
    return this.#loading;
  }

  async refreshKey(id: string) {
    this.keys[id] = await translationApi.keyStatus(id);
  }

  async setKey(id: string, key: string) {
    this.keys[id] = await translationApi.setKey(id, key);
  }

  async save(patch: Partial<TranslationSettings>) {
    if (!this.settings) await this.load();
    this.settings = await translationApi.saveSettings({ ...this.settings!, ...patch });
  }

  /** The language to translate into: the setting, else the app language. */
  get target() {
    return this.settings?.target || this.appTarget;
  }

  name(code: string) {
    if (code === AUTO) return 'Detect';
    return this.languages.find((l) => l.code === code)?.name ?? code;
  }

  provider(id: string) {
    return this.providers.find((p) => p.id === id);
  }

  /** What the engine row says about the chosen engine: its name and one detail line. */
  engine(mode = this.settings?.mode ?? 'online'): { title: string; detail: string; icon: string } {
    const s = this.settings;
    const ai = mode === 'device' && s?.deviceModel ? this.aiModels.find((m) => m.id === s.deviceModel) : null;
    if (ai)
      return { title: ai.name, detail: 'AI model on this computer, nothing leaves it', icon: 'monitor' };
    if (mode === 'device')
      return {
        title: 'On this computer',
        detail: 'Bergamot models, nothing leaves the computer',
        icon: 'monitor',
      };
    if (mode === 'key' && s) {
      const p = this.provider(s.provider);
      const k = this.keys[s.provider];
      const model = s.model || p?.defaultModel || 'choose a model';
      const key = p?.key === 'none' ? 'no key needed' : k?.hasKey ? `Key ••••${k.last4}` : 'Add a key';
      return {
        title: p?.name ?? s.provider,
        detail: `${key} · ${model}`,
        icon: p?.key === 'none' ? 'monitor' : 'lock',
      };
    }
    return { title: 'Google Translate', detail: 'The text goes to Google; nothing else.', icon: 'globe' };
  }

  /** Whether the chosen engine is ready to use (a key is set, a model is picked). */
  get ready(): boolean {
    const s = this.settings;
    if (!s) return false;
    if (s.mode !== 'key') return true;
    const p = this.provider(s.provider);
    if (!p) return false;
    if (p.key === 'required' && !this.keys[s.provider]?.hasKey) return false;
    return Boolean(s.model || p.defaultModel);
  }
}

export const translation = new TranslationStore();
