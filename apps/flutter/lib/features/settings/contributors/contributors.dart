/// The Contributors list (`contracts/contributors.json`, `docs/contributors.md`), ported from iOS `MangaCore`
/// `Contributors.swift` and `ContributorsStore` (`Settings/ContributorsView.swift`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../l10n/l10n.dart';

enum ContributorPlatform {
  github,
  reddit,
  discord,
  other;

  /// The platform's name (GitHub, Reddit and Discord are names).
  String labelIn(L10n l10n) => switch (this) {
    github => 'GitHub',
    reddit => 'Reddit',
    discord => 'Discord',
    other => l10n.settingsContributorsPlatformOther,
  };

  /// [labelIn] in the device's language.
  String get label => labelIn(currentL10n());
}

class Contribution {
  const Contribution({required this.text, this.feature, this.kind});

  final String text;

  /// A feature id (for example `discord-presence`) so a screen can find its credit.
  final String? feature;

  /// `code` or `idea`; missing means `idea`.
  final String? kind;
}

/// One person on the Contributors page.
class Contributor {
  const Contributor({
    required this.id,
    required this.name,
    required this.handle,
    required this.platform,
    this.url,
    this.avatar,
    this.since = '',
    this.contributions = const [],
  });

  final String id;
  final String name;
  final String handle;
  final ContributorPlatform platform;
  final Uri? url;
  final Uri? avatar;
  final String since;
  final List<Contribution> contributions;

  /// Code group when any contribution has `kind: "code"`; a missing or other kind counts as an idea.
  bool get isCode => contributions.any((c) => c.kind == 'code');
}

typedef ContributorGroups = ({List<Contributor> code, List<Contributor> ideas});

abstract final class Contributors {
  /// Parses the file; null unless it is a JSON object with `version: 1`. Unknown platforms become `other`; entries
  /// without `id` or `name` are dropped.
  static List<Contributor>? parse(String text) {
    Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (root is! Map || root['version'] != 1 || root['contributors'] is! List) return null;
    final people = <Contributor>[];
    for (final entry in root['contributors'] as List) {
      if (entry is! Map) continue;
      final id = _nonEmpty(entry['id']), name = _nonEmpty(entry['name']);
      if (id == null || name == null) continue;
      final contributions = <Contribution>[
        for (final item in entry['contributions'] is List ? entry['contributions'] as List : const [])
          if (item is Map && _nonEmpty(item['text']) != null)
            Contribution(text: _nonEmpty(item['text'])!, feature: _nonEmpty(item['feature']), kind: _nonEmpty(item['kind'])),
      ];
      final platform = entry['platform'];
      people.add(
        Contributor(
          id: id,
          name: name,
          handle: _nonEmpty(entry['handle']) ?? name,
          platform: ContributorPlatform.values.firstWhere((v) => v.name == platform, orElse: () => ContributorPlatform.other),
          url: _webUrl(_nonEmpty(entry['url'])),
          avatar: _webUrl(_nonEmpty(entry['avatar'])),
          since: entry['since'] is String ? entry['since'] as String : '',
          contributions: contributions,
        ),
      );
    }
    return people;
  }

  /// Code first, then Ideas and reports; oldest `since` first in each (ties keep file order).
  static ContributorGroups group(List<Contributor> people) {
    List<Contributor> sorted(Iterable<Contributor> list) {
      final indexed = list.toList().asMap().entries.toList()
        ..sort((a, b) {
          final bySince = a.value.since.compareTo(b.value.since);
          return bySince != 0 ? bySince : a.key.compareTo(b.key);
        });
      return [for (final e in indexed) e.value];
    }

    return (code: sorted(people.where((c) => c.isCode)), ideas: sorted(people.where((c) => !c.isCode)));
  }

  /// The entry thanked for a feature, if any.
  static Contributor? credit(String feature, List<Contributor> people) {
    for (final person in people) {
      if (person.contributions.any((c) => c.feature == feature)) return person;
    }
    return null;
  }

  static String? _nonEmpty(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  static Uri? _webUrl(String? text) {
    if (text == null) return null;
    final url = Uri.tryParse(text);
    if (url == null || !const ['http', 'https'].contains(url.scheme.toLowerCase())) return null;
    return url;
  }
}

/// Where the list comes from: the cached copy, the bundled file, and the public file. Tests override
/// [contributorsSourceProvider].
class ContributorsSource {
  const ContributorsSource();

  static final remoteUrl = Uri.parse('https://raw.githubusercontent.com/yorinapp/yorin/main/contracts/contributors.json');

  Future<File?> _cacheFile() async {
    try {
      return File(p.join((await getApplicationCacheDirectory()).path, 'contributors.json'));
    } on Object {
      return null;
    }
  }

  Future<String?> cached() async {
    final file = await _cacheFile();
    try {
      return file != null && file.existsSync() ? await file.readAsString() : null;
    } on Object {
      return null;
    }
  }

  Future<String?> bundled() async {
    try {
      return await rootBundle.loadString('assets/contributors.json');
    } on Object {
      return null;
    }
  }

  /// The public file, or null on any failure (15 s timeout, status 200 only).
  Future<String?> fetch() async {
    try {
      final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 15)));
      final response = await dio.getUri<String>(remoteUrl, options: Options(responseType: ResponseType.plain));
      return response.statusCode == 200 ? response.data : null;
    } on Object {
      return null;
    }
  }

  Future<void> save(String text) async {
    final file = await _cacheFile();
    try {
      await file?.writeAsString(text, flush: true);
    } on Object {
      // A cache that cannot be written keeps the list shown.
    }
  }
}

final contributorsSourceProvider = Provider<ContributorsSource>((ref) => const ContributorsSource());

/// iOS `ContributorsStore`: the cached copy, else the bundled file; [refresh] fetches the public file once per
/// launch and keeps what is shown on any failure.
final contributorsProvider = NotifierProvider<ContributorsNotifier, List<Contributor>>(ContributorsNotifier.new);

class ContributorsNotifier extends Notifier<List<Contributor>> {
  bool _refreshed = false;
  bool _fetched = false;

  @override
  List<Contributor> build() {
    unawaited(_load());
    return const [];
  }

  Future<void> _load() async {
    final source = ref.read(contributorsSourceProvider);
    final list = Contributors.parse(await source.cached() ?? '') ?? Contributors.parse(await source.bundled() ?? '');
    if (list != null && !_fetched) state = list;
  }

  /// One fetch per launch; any failure keeps what is shown.
  Future<void> refresh() async {
    if (_refreshed) return;
    _refreshed = true;
    final source = ref.read(contributorsSourceProvider);
    final text = await source.fetch();
    final list = text == null ? null : Contributors.parse(text);
    if (list == null) return;
    _fetched = true;
    state = list;
    await source.save(text!);
  }
}
