/// "Translate subtitles" on a TV (board "TV translate"): a panel on the right of the player with From, To, Translate
/// with and the Translate button. The D-pad moves between the rows, OK on a language or engine row opens a choice list,
/// OK on Translate starts and closes the panel, Back closes it.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/translation/translation_settings.dart';
import '../../design/tv/tv.dart';
import '../../domain/translation/languages.dart';
import '../../l10n/l10n.dart';
import '../../player/player_model.dart';
import '../settings/settings_providers.dart';
import '../../domain/translation/providers.dart';
import '../translation/translation_key_screen.dart' show translationProviderName;
import '../translation/translation_service.dart';
import '../translation/translation_ui.dart';
import 'tv_panels.dart';

Future<void> showTvTranslatePanel(BuildContext context, PlayerModel model) {
  final container = ProviderScope.containerOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.l10n.translationTvTitle,
    barrierColor: const Color(0x73080709),
    transitionDuration: const Duration(milliseconds: 160),
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0.15, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
      child: FadeTransition(opacity: animation, child: child),
    ),
    pageBuilder: (context, _, _) => UncontrolledProviderScope(
      container: container,
      child: TvShortcuts(child: TvTranslatePanel(model: model)),
    ),
  );
}

class TvTranslatePanel extends ConsumerStatefulWidget {
  const TvTranslatePanel({super.key, required this.model});

  final PlayerModel model;

  @override
  ConsumerState<TvTranslatePanel> createState() => _TvTranslatePanelState();
}

class _TvTranslatePanelState extends ConsumerState<TvTranslatePanel> {
  late String _source = ref.read(stringSettingProvider(TranslationKeys.source));
  late String _target = ref.read(translationTargetProvider);
  late String _mode = ref.read(stringSettingProvider(TranslationKeys.mode));

  Future<void> _pickLanguage({required bool source}) async {
    final l10n = context.l10n;
    final codes = [if (source) translationAuto, for (final l in translationLanguages) l.code];
    final picked = await showTvChoicePanel<String>(
      context,
      title: source ? l10n.translationFrom : l10n.translationTo,
      choices: [for (final c in codes) (c, translationLanguageLabel(c, l10n.translationDetect))],
    );
    if (picked != null && mounted) setState(() => source ? _source = picked : _target = picked);
  }

  Future<void> _pickMode() async {
    final l10n = context.l10n;
    final picked = await showTvChoicePanel<String>(
      context,
      title: l10n.translationTranslateWith,
      choices: [('online', l10n.translationModeOnline), ('device', l10n.translationModeDevice), ('key', l10n.translationModeKey)],
    );
    if (picked != null && mounted) setState(() => _mode = picked);
  }

  String _modeName(L10n l10n) => switch (_mode) {
    'device' => l10n.translationModeDevice,
    'key' => l10n.translationModeKey,
    _ => l10n.translationModeOnline,
  };

  String _modeNote(L10n l10n) => switch (_mode) {
    'device' => l10n.translationDeviceNote,
    'key' => _keyNote(l10n),
    _ => l10n.translationOnlineNote,
  };

  String _keyNote(L10n l10n) {
    final p = translationProvider(ref.read(stringSettingProvider(TranslationKeys.provider)));
    return p == null ? l10n.translationAddKey : l10n.translationKeyNote(translationProviderName(l10n, p));
  }

  void _start() {
    final model = widget.model;
    final track = model.translatableSubtitle;
    Navigator.of(context).pop();
    if (track == null) {
      model.flash(context.l10n.translationNeedsFile);
      return;
    }
    ref.read(stringSettingProvider(TranslationKeys.source).notifier).set(_source);
    ref.read(stringSettingProvider(TranslationKeys.mode).notifier).set(_mode);
    model.translateSubtitle(track, from: _source, to: _target, mode: _mode, fromPosition: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = TvLayout.of(context);
    final track = widget.model.translatableSubtitle;
    final session = widget.model.session;
    const hint = Color(0xFFA7A5B0);
    return DefaultTextStyle(
      style: TextStyle(color: const Color(0xFFF4F3F7), fontSize: layout.px(26), decoration: TextDecoration.none, fontWeight: FontWeight.w400),
      child: Align(
        alignment: Alignment.centerRight,
        child: FocusScope(
          child: FocusTraversalGroup(
            child: Container(
              width: layout.px(780),
              height: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: layout.px(48), vertical: layout.px(54)),
              decoration: const BoxDecoration(
                color: Color(0xFF1A1920),
                boxShadow: [BoxShadow(color: Color(0x80000000), blurRadius: 60, offset: Offset(-30, 0))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: layout.px(18),
                children: [
                  Text(
                    session.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: hint, fontSize: layout.px(21), fontWeight: FontWeight.w700, decoration: TextDecoration.none),
                  ),
                  Text(l10n.translationTvTitle, style: TextStyle(fontSize: layout.px(45), fontWeight: FontWeight.w800, decoration: TextDecoration.none)),
                  _Row(
                    title: l10n.translationFrom,
                    note: track == null ? l10n.translationNeedsFile : l10n.translationTvDetectHint(track.label),
                    value: translationLanguageLabel(_source, l10n.translationDetect),
                    autofocus: true,
                    onSelect: () => _pickLanguage(source: true),
                  ),
                  _Row(
                    title: l10n.translationTo,
                    value: translationLanguageLabel(_target, l10n.translationDetect),
                    onSelect: () => _pickLanguage(source: false),
                  ),
                  _Row(title: l10n.translationTranslateWith, note: _modeNote(l10n), value: _modeName(l10n), onSelect: _pickMode),
                  _Row(title: l10n.translationTranslate, note: l10n.translationStartAtPosition, primary: true, onSelect: _start),
                  const Spacer(),
                  Text(l10n.translationTvFooter, style: TextStyle(color: const Color(0xFF8E8B96), fontSize: layout.px(21), decoration: TextDecoration.none)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.onSelect, this.note, this.value, this.autofocus = false, this.primary = false});

  final String title;
  final String? note;
  final String? value;
  final bool autofocus;
  final bool primary;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final dark = primary;
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onSelect,
      semanticLabel: title,
      borderRadius: BorderRadius.circular(layout.px(24)),
      focusedScale: 1.03,
      child: Container(
        constraints: BoxConstraints(minHeight: layout.px(90)),
        padding: EdgeInsets.symmetric(horizontal: layout.px(24), vertical: layout.px(12)),
        color: dark ? const Color(0xFFFFFFFF) : const Color(0x12FFFFFF),
        child: Row(
          spacing: layout.px(21),
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: layout.px(25),
                      fontWeight: FontWeight.w700,
                      color: dark ? const Color(0xFF0F0E13) : const Color(0xFFF4F3F7),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  if (note != null)
                    Text(
                      note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: layout.px(19),
                        color: dark ? const Color(0xFF4A4856) : const Color(0xFFA7A5B0),
                        decoration: TextDecoration.none,
                      ),
                    ),
                ],
              ),
            ),
            if (value != null)
              Text(value!, style: TextStyle(fontSize: layout.px(24), fontWeight: FontWeight.w700, color: const Color(0xFFF6A8CD), decoration: TextDecoration.none)),
          ],
        ),
      ),
    );
  }
}
