import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/search/search_logic.dart';
import '../../features/tv/tv_host.dart';
import 'tv_section.dart';

/// Builds the TV page of a section (null: a phone screen in a shell branch). The shell reads it so a test can swap
/// the pages for plain focus targets.
typedef TvPageBuilder = Widget? Function(TvSection section, SearchScope searchScope);

final tvPageBuilderProvider = Provider<TvPageBuilder>(
  (ref) => (section, searchScope) => buildTvPage(section, searchScope: searchScope),
);
