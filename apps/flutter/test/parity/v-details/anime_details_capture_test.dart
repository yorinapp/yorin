// Parity capture of anime details, as `design-reference/ios/anime-details-*.png`: Frieren from the bundled Shiori
// Demo source, in the library, 12 episodes, resumed at E5, Sub and Dub, pushed on the Library tab.
// The page's model is replaced with that state (no network). Writes to `design-reference/flutter-ios/`.
import 'package:cupertino_ui/cupertino_ui.dart' show CustomScrollView, Offset;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/features/media_show/detail/media_detail_model.dart';
import 'package:yorin/features/media_show/detail/media_detail_screen.dart';
import 'package:yorin/features/media_show/media_target.dart';
import 'package:yorin/features/media_show/show/anilist_show.dart';
import 'package:yorin/features/media_show/show/show_info.dart';
import 'package:yorin/sources/media/media_models.dart';

import '../parity_harness.dart';
import 'details_fixtures.dart';

const _description = 'A demo title from the bundled Shiori Demo source. Every episode plays the player\'s test clip, so '
    'the whole flow works offline. The party\'s journey ended long ago; the elf mage who outlived them sets out again.';

final _target = MediaTarget(sourceId: 9001, url: 'demo/frieren', title: "Frieren: Beyond Journey's End", coverUrl: fixtureCover('frieren'));

class _FrierenModel extends MediaDetailModel {
  _FrierenModel(super.target);

  @override
  MediaDetailState build() => MediaDetailState(
        media: MediaRecord(
          id: 1,
          sourceId: 9001,
          url: 'demo/frieren',
          title: "Frieren: Beyond Journey's End",
          thumbnailUrl: fixtureCover('frieren'),
          favorite: true,
          description: _description,
          genre: 'Adventure, Drama, Fantasy',
        ),
        detail: MediaDetail.fromJson({
          'url': 'demo/frieren',
          'title': "Frieren: Beyond Journey's End",
          'type': 'TV',
          'genres': ['Adventure', 'Drama', 'Fantasy'],
          'subCount': 28,
          'dubCount': 28,
          'description': _description,
          'status': 'Finished',
          'studios': ['MADHOUSE'],
        }),
        episodes: [
          for (var e = 1; e <= 12; e++)
            MediaEpisodeRecord(
              id: e,
              mediaId: 1,
              url: 'demo/frieren/$e',
              name: const ['The Journey\'s End', 'It Didn\'t Have to Be Magic...', 'Killing Magic'][(e - 1) % 3],
              episodeNumber: e.toDouble(),
              sourceOrder: e,
              seen: e < 5,
              positionMs: e == 5 ? 600000 : 0,
              durationMs: 1440000,
            ),
        ],
        sourceName: 'Shiori Demo',
        baseUrl: 'https://demo.shiori.app',
        info: const ShowInfo(
          anilist: AniListShow(
            id: 154587,
            title: "Frieren: Beyond Journey's End",
            format: 'TV',
            status: 'FINISHED',
            seasonYear: 2023,
            episodes: 28,
            averageScore: 90,
            genres: ['Adventure', 'Drama', 'Fantasy'],
            studios: ['MADHOUSE'],
            characters: [
              ShowCharacter(person: ShowPerson(id: 1, name: 'Frieren'), role: 'MAIN'),
              ShowCharacter(person: ShowPerson(id: 2, name: 'Fern'), role: 'MAIN'),
            ],
            relations: [
              ShowRelation(anilistId: 182255, relation: 'SEQUEL', type: 'ANIME', title: "Frieren: Beyond Journey's End Season 2", format: 'TV'),
            ],
          ),
        ),
      );

  @override
  Future<void> load() async {}
}

void main() {
  setUpAll(loadParityFonts);

  parityCapture(
    'anime-details',
    tab: ParityTab.library,
    pushed: true,
    overrides: [...detailsOverrides(const []), mediaDetailProvider.overrideWith2(_FrierenModel.new)],
    (context) => MediaDetailScreen(target: _target),
    prepare: precacheParityImages,
  );

  parityCapture(
    'anime-details-scrolled',
    tab: ParityTab.library,
    pushed: true,
    overrides: [...detailsOverrides(const []), mediaDetailProvider.overrideWith2(_FrierenModel.new)],
    (context) => MediaDetailScreen(target: _target),
    prepare: (tester) async {
      await precacheParityImages(tester);
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -700));
      await tester.pump(const Duration(milliseconds: 600));
    },
  );
}
