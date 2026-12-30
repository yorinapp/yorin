/// "Use for other titles": whether the engine's CloudStream extensions also look for streams of films and series from
/// search and other sources (iOS `YorinServerOtherTitles`). A main switch changes every installed extension; each has
/// its own. Pure rules; the engine API is `GET|POST <token>/extensions/<internalName>/settings`.
library;

import 'yorin_server_client.dart' show YorinServerExtension;

abstract final class YorinServerOtherTitles {
  /// The engine's answer: `{"internalName", "useForOtherTitles", "useForOtherTitlesDefault"}`.
  static OtherTitlesSettings? settings(Object? json) {
    if (json is! Map || json['internalName'] is! String || json['useForOtherTitles'] is! bool) return null;
    final use = json['useForOtherTitles'] as bool;
    return OtherTitlesSettings(
      internalName: json['internalName'] as String,
      useForOtherTitles: use,
      useForOtherTitlesDefault: json['useForOtherTitlesDefault'] as bool? ?? use,
    );
  }

  /// The installed extensions that report the setting, in their order.
  static List<YorinServerExtension> switchable(List<YorinServerExtension> extensions) => [
        for (final e in extensions)
          if (e.isInstalled && e.useForOtherTitles != null) e,
      ];

  /// Whether to offer the setting at all: at least one installed extension reports it (an engine that isn't running,
  /// or is too old, reports nothing).
  static bool isAvailable(List<YorinServerExtension> extensions) => switchable(extensions).isNotEmpty;

  /// The main switch: on when every switchable extension is on.
  static bool allOn(List<YorinServerExtension> extensions) {
    final list = switchable(extensions);
    return list.isNotEmpty && list.every((e) => e.useForOtherTitles == true);
  }

  /// The extensions the main switch must change to reach [on].
  static List<YorinServerExtension> toChange(List<YorinServerExtension> extensions, {required bool to}) => [
        for (final e in switchable(extensions))
          if (e.useForOtherTitles != to) e,
      ];
}

/// What the engine answers to a read or write of the setting.
class OtherTitlesSettings {
  const OtherTitlesSettings({required this.internalName, required this.useForOtherTitles, required this.useForOtherTitlesDefault});
  final String internalName;
  final bool useForOtherTitles;
  final bool useForOtherTitlesDefault;
}
