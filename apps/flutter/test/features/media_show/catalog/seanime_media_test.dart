import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/media_show/catalog/seanime_media.dart';

void main() {
  const specials = CatalogMedia(id: 1, romaji: 'Example Show Specials');
  const show = CatalogMedia(id: 2, idMal: 7, romaji: 'Example Show', format: 'TV', episodes: 12, seasonYear: 2023);

  test('the entry carries the fields a Seanime provider builds its ids from', () {
    final media = SeanimeMedia.of(show);
    expect([media['id'], media['idMal'], media['episodeCount'], media['format']], [2, 7, 12, 'TV']);
    expect(media['startDate'], {'year': 2023});
  });

  test('a typed search takes the entry the words name, else the first', () {
    expect(SeanimeMedia.pick([specials, show], 'example show')!['id'], 2);
    expect(SeanimeMedia.pick([specials, show], 'exam')!['id'], 1);
    expect(SeanimeMedia.pick(const [], 'exam'), isNull);
  });
}
