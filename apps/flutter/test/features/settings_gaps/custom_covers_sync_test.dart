import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:yorin/data/account/folder/manga/sync_extras.dart';
import 'package:yorin/features/details/custom_covers.dart';

void main() {
  late Directory dir;
  late int now;
  late CustomCovers covers;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('custom_covers');
    now = 1000;
    covers = CustomCovers(directory: () async => dir, clock: () => DateTime.fromMillisecondsSinceEpoch(now));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List jpeg(int w, int h) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h), quality: 90));

  test('setting and resetting a cover are logged with their time for folder sync', () async {
    await covers.set(jpeg(40, 60), 5);
    expect(await covers.withCover(), {5});
    expect((await covers.log())[5]!.changedAt, 1000);
    expect((await covers.log())[5]!.name, isNull);

    now = 2000;
    await covers.reset(5);
    expect(await covers.withCover(), isEmpty);
    expect((await covers.log())[5]!.changedAt, 2000);
    // The log file is never taken for a cover.
    expect(await covers.withCover(), isEmpty);
  });

  test('a synced cover keeps the other device\'s time and name, and a non-image is refused', () async {
    await covers.applySynced(jpeg(10, 10), name: 'abc', changedAt: 777, mangaId: 8);
    expect(await covers.withCover(), {8});
    expect((await covers.log())[8]!.name, 'abc');
    expect((await covers.log())[8]!.changedAt, 777);
    expect(
      () => covers.applySynced(Uint8List.fromList([1, 2, 3]), name: 'x', changedAt: 1, mangaId: 9),
      throwsA(isA<FormatException>()),
    );
    expect(await covers.withCover(), {8});
  });

  test('the copy for the folder is a JPEG of at most 600 pixels on the long side', () async {
    await covers.set(jpeg(1200, 900), 3);
    final copy = (await covers.syncCopy(3))!;
    final decoded = img.decodeJpg(copy)!;
    expect(decoded.width, 600);
    expect(decoded.height, 450);
    await covers.set(jpeg(100, 200), 4);
    expect(img.decodeJpg((await covers.syncCopy(4))!)!.height, 200);
    expect(await covers.syncCopy(99), isNull);
  });

  test('the cover name is 32 hex characters of the SHA-256', () {
    expect(AppSyncExtras.coverName([1, 2, 3]), hasLength(32));
    expect(AppSyncExtras.coverName(const []), 'e3b0c44298fc1c149afbf4c8996fb924');
  });
}
