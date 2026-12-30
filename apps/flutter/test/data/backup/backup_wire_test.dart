// The wire rules of the backup codec, byte for byte, and the old layouts it still reads.
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';
import 'package:yorin/data/backup/wire.dart';

Uint8List message(void Function(ProtoWriter w) build) => encodeMessage(build);

void main() {
  group('wire', () {
    test(
      'a manga repo entry writes all three fields, even empty (iOS entryBytes)',
      () {
        final entry = BackupMangaSourceRepo(url: 'u', kind: 'aidoku').encode();
        expect(entry, [
          0x0A,
          0x01,
          0x75,
          0x12,
          0x00,
          0x1A,
          0x06,
          ...'aidoku'.codeUnits,
        ]);
      },
    );

    test('negative integers are sign-extended 10-byte varints, as kotlinx writes them', () {
      expect(message((w) => w.writeInt(1, -1)), [
        0x08, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01, //
      ]);
      final big = message((w) => w.writeInt(1, 8425771932667600381));
      final r = ProtoReader(big)..next();
      expect(r.readInt(), 8425771932667600381);
    });

    test('sint64 settings are zigzag, floats fixed32, doubles fixed64', () {
      final setting = BackupSetting(
        key: 'k',
        value: const IntSetting(-10),
      ).encode();
      expect(setting, [0x0A, 0x01, 0x6B, 0x18, 19]);
      expect(message((w) => w.writeFloat(9, 1)), [
        0x4D,
        0x00,
        0x00,
        0x80,
        0x3F,
      ]);
      expect(message((w) => w.writeDouble(8, 0.25)), [
        0x41,
        0,
        0,
        0,
        0,
        0,
        0,
        0xD0,
        0x3F,
      ]);
    });

    test('defaults are left out unless always is set', () {
      final w = ProtoWriter()
        ..writeInt(1, 0)
        ..writeBool(2, false)
        ..writeString(3, '')
        ..writeString(4, null, always: true)
        ..writeFloat(5, 0)
        ..writeDouble(6, 0);
      expect(w.toBytes(), isEmpty);
      expect(message((w) => w.writeBool(500, false, always: true)), [
        0xA0,
        0x1F,
        0x00,
      ]);
    });

    test('a packed run of varints reads like one value per tag', () {
      final packed = message((w) => w.writeBytes(17, [0x00, 0x01, 0x05]));
      final manga = BackupManga.decode([
        ...message((w) => w.writeInt(1, 1, always: true)),
        ...packed,
        ...message((w) => w.writeInt(17, 7, always: true)),
      ]);
      expect(manga.categories, [0, 1, 5, 7]);
    });

    test('unknown fields of every wire type are skipped', () {
      final bytes = message((w) {
        w.writeInt(1, 42, always: true);
        w.writeInt(9999, 5);
        w.writeDouble(9998, 1.5);
        w.writeFloat(9997, 2.5);
        w.writeString(9996, 'skip me');
        w.writeString(2, '/m', always: true);
      });
      final manga = BackupManga.decode(bytes);
      expect((manga.source, manga.url), (42, '/m'));
    });

    test('a foreign type at one of our numbers reads as the default, not an error', () {
      final chapter = message((w) {
        w.writeString(1, '/c/1', always: true);
        w.writeString(2, 'Chapter 1', always: true);
        // Ours is a varint, here a string
        w.writeString(10, 'ten');
        // Ours is a boolean, here a message
        w.writeString(4, 'yes');
      });
      final bytes = message((w) {
        w.writeInt(1, 7, always: true);
        w.writeString(2, '/m', always: true);
        // Ours is an int, here a string
        w.writeString(8, 'ongoing');
        // Ours is a long, here a string
        w.writeString(13, 'today');
        w.writeBytes(16, chapter);
      });
      final manga = BackupManga.decode(bytes);
      expect((manga.source, manga.url, manga.status), (7, '/m', 0));
      expect(manga.chapters.single.url, '/c/1');
      expect(manga.chapters.single.name, 'Chapter 1');
      expect(manga.chapters.single.sourceOrder, 0);
      expect(manga.chapters.single.read, isFalse);
    });

    test('broken input is a BackupFormatException', () {
      final truncated = message((w) => w.writeString(1, 'hello')).sublist(0, 4);
      expect(
        () => Backup.decode(truncated),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => Backup.decode([0x0B]),
        throwsA(isA<BackupFormatException>()),
      ); // group
      expect(
        () => Backup.decode([0x08, 0xFF]),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () =>
            const BackupCodec(appId: 'x')
                .decode([0x1F, 0x8B, 0x08, 0x00, 0x01, 0x02]),
        throwsA(isA<BackupFormatException>()),
      );
      // A real backup cut off halfway is refused, not restored in part.
      const codec = BackupCodec(appId: 'x');
      final file = codec.encode(
        Backup(
          manga: [
            for (var i = 0; i < 50; i++)
              BackupManga(source: i, url: '/m/$i', title: 'Title $i'),
          ],
        ),
      );
      expect(
        () => codec.decode(file.sublist(0, file.length ~/ 2)),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('old layouts', () {
    test('the old source list (100) and history (102) use field 0', () {
      final source = message((w) {
        w.writeString(0, 'Old');
        w.writeInt(1, 77);
      });
      final history = message((w) {
        w.writeString(0, '/c/1');
        w.writeInt(1, 1000);
        w.writeInt(2, 30);
      });
      final manga = message((w) {
        w.writeInt(1, 77, always: true);
        w.writeString(2, '/m', always: true);
        w.writeBytes(102, history);
        w.writeInt(14, 3);
      });
      final backup = Backup.decode(
        message((w) {
          w.writeBytes(1, manga);
          w.writeBytes(100, source);
        }),
      );
      expect(backup.sources, [BackupSource(name: 'Old', sourceId: 77)]);
      expect(backup.manga.single.history, [
        BackupHistory(url: '/c/1', lastRead: 1000, readDuration: 30),
      ]);
      expect(backup.manga.single.viewerFlags, 3, reason: 'old viewer field 14');
    });

    test("Aniyomi's old layout (3/4/103) goes first unless 500 says false", () {
      Uint8List anime(String url) => BackupAnime(source: 1, url: url).encode();
      final category = BackupCategory(name: 'Old').encode();
      final source = BackupSource(
        name: 'S',
        sourceId: 1,
      ).encode(alwaysId: true);
      final both = message((w) {
        w.writeBytes(3, anime('/old'));
        w.writeBytes(4, category);
        w.writeBytes(103, source);
        w.writeBytes(501, anime('/new'));
      });
      final legacy = Backup.decode(both);
      expect(legacy.anime.map((a) => a.url), ['/old', '/new']);
      expect(legacy.animeCategories.single.name, 'Old');
      expect(legacy.animeSources.single.sourceId, 1);

      final current = Backup.decode([
        ...message((w) => w.writeBool(500, false, always: true)),
        ...both,
      ]);
      expect(current.anime.map((a) => a.url), ['/new']);
      expect(current.animeCategories, isEmpty);
    });

    test(
      'an old track carries its media id in field 3; novel tracks ignore it',
      () {
        final bytes = message((w) {
          w.writeInt(1, 2, always: true);
          w.writeInt(2, 0, always: true);
          w.writeInt(3, 154587);
        });
        expect(BackupTracking.decode(bytes).mediaId, 154587);
        expect(BackupAnimeTracking.decode(bytes).mediaId, 154587);
        expect(BackupNovelTrack.decode(bytes).remoteId, 0);
        expect(BackupNovelTrack(syncId: 2).encode(), [0x08, 0x02, 0x10, 0x00]);
      },
    );
  });

  group('top level', () {
    test('a manga-only backup has no media or extras fields', () {
      final backup = Backup(
        manga: [BackupManga(source: 1, url: '/m', title: 'T')],
        extras: ShioriExtras(appId: ShioriExtras.iosAppId),
      );
      expect(backup.encode(), backup.encodeMangaOnly());
    });

    test(
      'media adds 500 = false before 501–503; fields go in kotlinx order',
      () {
        final backup = Backup(
          manga: [BackupManga(source: 1, url: '/m')],
          cloudStreamRepos: [BackupCloudStreamRepo(url: 'https://r')],
          queue: [BackupQueueEntry(source: 1, url: '/m')],
          novels: [BackupNovel(source: 2, url: '/n')],
          extras: ShioriExtras(
            appId: ShioriExtras.androidAppId,
            novelRepos: [BackupNovelSourceRepo(url: 'https://n')],
          ),
          animeSources: [BackupSource(name: '', sourceId: 0)],
          extensionRepos: [
            BackupExtensionRepo(
              indexUrl: 'i',
              name: 'n',
              signingKey: 'k',
              contactWebsite: 'w',
            ),
          ],
        );
        final order = <int>[];
        final r = ProtoReader(backup.encode());
        while (r.next()) {
          order.add(r.field);
          r.skip();
        }
        expect(order, [1, 106, 500, 503, 7700, 7701, 7704, 7705]);
        expect(Backup.decode(backup.encode()), backup);
        // The anime source id is always written, even 0.
        expect(backup.animeSources.single.encode(alwaysId: true), [0x10, 0x00]);
      },
    );

    test(
      "Mihon's extension repo keeps kotlinx's field order and its nulls",
      () {
        final repo = BackupExtensionRepo(
          indexUrl: 'i',
          name: '',
          badgeLabel: 'b',
          signingKey: 'k',
          contactWebsite: 'w',
          isLegacy: false,
        );
        final fields = <int>[];
        final r = ProtoReader(repo.encode());
        while (r.next()) {
          fields.add(r.field);
          r.skip();
        }
        expect(fields, [1, 2, 3, 5, 4, 7]);
        expect(BackupExtensionRepo.decode(repo.encode()), repo);
      },
    );

    test("Mihon's manga extras pass through, written only when set", () {
      final manga = BackupManga(
        source: 1,
        url: '/m',
        favoriteModifiedAt: 0,
        excludedScanlators: ['A'],
        notes: 'note',
        initialized: true,
        nextUpdate: 99,
      );
      expect(BackupManga.decode(manga.encode()), manga);
      expect(BackupManga(source: 1, url: '/m').encode(), [
        0x08,
        0x01,
        0x12,
        0x02,
        0x2F,
        0x6D,
        0xA0,
        0x06,
        0x01,
      ]);
    });

    test('the queue writes its count only when set', () {
      expect(BackupQueueEntry(source: 1, url: '/m').encode(), [
        0x08,
        0x01,
        0x12,
        0x02,
        0x2F,
        0x6D,
      ]);
      final counted = BackupQueueEntry(source: 1, url: '/m', dailyCount: 3);
      expect(BackupQueueEntry.decode(counted.encode()), counted);
    });
  });

  group('extras', () {
    test(
      'every setting type round-trips; the value is written even when empty',
      () {
        final settings = [
          BackupSetting(key: 'b', value: const BoolSetting(false)),
          BackupSetting(key: 'i', value: const IntSetting(0)),
          BackupSetting(key: 'd', value: const DoubleSetting(0)),
          BackupSetting(key: 's', value: const StringSetting('')),
          BackupSetting(key: 'l', value: const StringListSetting(['a', 'b'])),
        ];
        for (final s in settings.take(4)) {
          expect(s.encode().length, greaterThan(3), reason: s.key);
        }
        final extras = ShioriExtras(appId: 'shiori-ios', settings: settings);
        expect(ShioriExtras.decode(extras.encode()), extras);
        final empty = BackupSetting(
          key: 'e',
          value: const StringListSetting([]),
        );
        expect(BackupSetting.decode(empty.encode()), empty);
      },
    );

    test('an add-on without field 4 reads as disabled; a new one is enabled and writes it', () {
      final bytes = message((w) => w.writeString(1, 'https://a', always: true));
      expect(BackupStremioAddon.decode(bytes).enabled, isFalse);
      final addon = BackupStremioAddon(transportUrl: 'https://a');
      expect(addon.encode(), [...bytes, 0x20, 0x01]);
    });

    test('the codec stamps its app id; the platform picks it', () {
      expect(backupAppIdFor('ios'), 'shiori-ios');
      expect(backupAppIdFor('android'), 'shiori-android');
      expect(() => backupAppIdFor('linux'), throwsArgumentError);
      const codec = BackupCodec(appId: ShioriExtras.androidAppId);
      final extras = codec.extras(
        mangaRepos: [BackupMangaSourceRepo(url: 'u', kind: 'yorin-js')],
      );
      expect((extras.appId, extras.formatVersion), ('shiori-android', 1));
      final file = codec.encode(Backup(extras: extras));
      expect(BackupCodec.isGzip(file), isTrue);
      expect(codec.decode(file).extras, extras);
    });

    test('the codec reads bare protobuf as well as gzip', () {
      const codec = BackupCodec(appId: ShioriExtras.iosAppId);
      final backup = Backup(
        manga: [BackupManga(source: 3, url: '/x', title: 'X')],
      );
      expect(codec.decode(backup.encode()), backup);
      expect(codec.decode(gzip.encode(backup.encode())), backup);
    });
  });
}
