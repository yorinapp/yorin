/// Yorin's localized strings (lib/l10n/README.md).
///
/// With a [BuildContext], in widgets: `context.l10n.backupTitle`.
///
/// Without one (providers, services, domain and data code), do not reach for a global context:
/// - preferably return data (an enum, an error type) and let the widget pick the text with `context.l10n`;
/// - or take the strings as a parameter, `String folderName(L10n l10n)`, and pass `context.l10n` from the widget;
/// - or, where no widget is involved at all (notifications, background work, share texts), use [currentL10n], the
///   strings of the device's language as the app resolves it.
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

/// The delegates and locales every app widget (the app, its tests and harnesses) passes to its `CupertinoApp`:
/// Yorin's strings, then cupertino_ui's own (not the generated [L10n.localizationsDelegates], whose Cupertino and
/// Material delegates are flutter_localizations' deprecated ones that cupertino_ui widgets do not read).
const l10nDelegates = <LocalizationsDelegate<dynamic>>[L10n.delegate, ...GlobalCupertinoLocalizations.delegates];
const l10nLocales = L10n.supportedLocales;

extension L10nContext on BuildContext {
  /// The strings of this context's locale. Falls back to English under a test or tool app built without
  /// [l10nDelegates], so a widget never fails for want of them.
  L10n get l10n => Localizations.of<L10n>(this, L10n) ?? _english;
}

final L10n _english = lookupL10n(const Locale('en'));

/// The strings of the device's preferred language that Yorin supports (English when none), for code with no
/// [BuildContext]. Read it when the text is made, not once at startup: the language can change while the app runs.
L10n currentL10n() =>
    lookupL10n(basicLocaleListResolution(PlatformDispatcher.instance.locales, L10n.supportedLocales));
