import 'package:yorin/data/suggestions/suggestions_service.dart';
import 'package:yorin/domain/manga.dart' show SourceManga;
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/domain/suggestions/suggestions.dart';
import 'package:yorin/sources/manga_source.dart' show MangaSource;

/// No network in the parity boards: both Suggestions rows answer nothing.
class NoSuggestions extends SuggestionsService {
  NoSuggestions() : super(http: DioMediaHttp());

  @override
  Future<RecommendedResult> recommended({
    required String title,
    List<String> altTitles = const [],
    SuggestionIds tracked = const SuggestionIds(),
    bool anime = false,
    Set<SuggestionProvider> enabled = const {},
  }) async => const RecommendedResult([]);

  @override
  Future<List<SourceSuggestionItem>> fromSource({
    required MangaSource source,
    required SourceManga series,
    List<String> altTitles = const [],
  }) async => const [];
}
