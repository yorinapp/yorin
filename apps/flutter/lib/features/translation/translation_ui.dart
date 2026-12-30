/// Shared bits of the translation screens: error texts, language names, sizes and the language picker.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../data/translation/translation_engines.dart';
import '../../design/theme.dart';
import '../../domain/translation/languages.dart';
import '../../l10n/l10n.dart';

/// The user-facing text for a failure: a fixed sentence, then the provider's own message when it gave one.
String translationErrorText(L10n l10n, TranslationException e) {
  final base = switch (e.kind) {
    TranslationErrorKind.network => l10n.translationErrorNetwork,
    TranslationErrorKind.rateLimited => l10n.translationErrorRateLimited,
    TranslationErrorKind.auth => l10n.translationErrorAuth,
    TranslationErrorKind.badReply => l10n.translationErrorBadReply,
    TranslationErrorKind.unsupported => l10n.translationErrorUnsupported,
    TranslationErrorKind.unavailable => l10n.translationErrorUnavailable,
    TranslationErrorKind.other => '',
  };
  final detail = e.kind == TranslationErrorKind.network || e.message.isEmpty ? '' : e.message;
  if (base.isEmpty) return detail.isEmpty ? l10n.translationErrorBadReply : detail;
  return detail.isEmpty || e.kind == TranslationErrorKind.badReply ? base : '$base ($detail)';
}

/// "Japanese", or [detect] for `auto`.
String translationLanguageLabel(String code, String detect) =>
    code == translationAuto ? detect : (translationLanguage(code)?.name ?? code);

/// "84 MB", "12 KB".
String translationSizeText(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).round()} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

/// "12:40" or "1:02:03" for [ms].
String translationClock(int ms) {
  final s = ms ~/ 1000;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// Pick a language from the table, with a search field. [allowDetect] adds "Detect" first. Null when dismissed.
Future<String?> showTranslationLanguagePicker(
  BuildContext context, {
  required String selected,
  bool allowDetect = false,
}) => showCupertinoModalPopup<String>(
  context: context,
  builder: (_) => _LanguagePicker(selected: selected, allowDetect: allowDetect),
);

class _LanguagePicker extends StatefulWidget {
  const _LanguagePicker({required this.selected, required this.allowDetect});

  final String selected;
  final bool allowDetect;

  @override
  State<_LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<_LanguagePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final q = _query.trim().toLowerCase();
    final entries = <(String, String)>[
      if (widget.allowDetect) (translationAuto, l10n.translationDetect),
      for (final lang in translationLanguages) (lang.code, lang.name),
    ].where((e) => q.isEmpty || e.$2.toLowerCase().contains(q) || e.$1.toLowerCase().contains(q)).toList();
    final height = MediaQuery.sizeOf(context).height * 0.7;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: CupertinoSearchTextField(
                placeholder: l10n.translationLanguageSearch,
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: entries.length,
                itemBuilder: (context, i) {
                  final (code, name) = entries[i];
                  return CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size.fromHeight(44),
                    onPressed: () => Navigator.of(context).pop(code),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Expanded(child: Text(name, style: TextStyle(color: palette.onSurface, fontSize: 17))),
                          if (code == widget.selected) Icon(CupertinoIcons.checkmark, size: 18, color: palette.primary),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
