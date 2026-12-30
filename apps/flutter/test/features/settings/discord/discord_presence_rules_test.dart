import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/settings/discord/discord_presence.dart';

typedef JsonMap = Map<String, Object?>;

void main() {
  final cases = ((jsonDecode(File('../../contracts/fixtures/logic-cases.json').readAsStringSync()) as JsonMap)['discordPresence']
          as JsonMap)['activity']
      as List<Object?>;

  group('discordPresence.activity (logic-cases.json)', () {
    for (final raw in cases) {
      final c = raw! as JsonMap;
      test(c['name']! as String, () {
        final activity = DiscordPresence.activity(
          DiscordPresenceEvent.fromJson(c['event']! as JsonMap),
          DiscordPresenceSettings.fromJson(c['settings']! as JsonMap),
          now: (c['now']! as num).toInt(),
        );
        expect(activity?.toJson(), c['expect']);
      });
    }
  });

  test('publicCover only lets AniList and TMDB through', () {
    expect(DiscordPresence.publicCover('https://s4.anilist.co/file/x.jpg'), isTrue);
    expect(DiscordPresence.publicCover('https://image.tmdb.org/t/p/w500/x.jpg'), isTrue);
    expect(DiscordPresence.publicCover('http://s4.anilist.co/x.jpg'), isFalse);
    expect(DiscordPresence.publicCover('https://user@s4.anilist.co/x.jpg'), isFalse);
    expect(DiscordPresence.publicCover('https://cdn.mangadex.org/x.jpg'), isFalse);
  });
}
