/// Discover and title pages (anime catalog, schedule, onboarding, title detail). Public surface of the feature.
library;

export 'catalog/catalog_models.dart';
export 'catalog/catalog_providers.dart' show aniListPlannerProvider, PlanResult, addToPlanToWatch;
export 'detail/episodes_tab.dart' show episodeDownloaderProvider;
export 'detail/media_detail_model.dart' show mediaDetailProvider, MediaDetailState;
export 'detail/media_detail_screen.dart' show MediaDetailScreen, stremioSourceIdProvider;
export 'detail/media_playback.dart' show MediaPlayback, streamResolversProvider, StreamResolver;
export 'discover/discover_layout.dart' show discoverPrefsProvider;
export 'discover/discover_screen.dart' show DiscoverScreen;
export 'discover/edit_discover_sheet.dart' show EditDiscoverPage, showEditDiscoverSheet;
export 'discover/media_onboarding.dart' show MediaOnboardingHost;
export 'discover/schedule_model.dart' show EpisodeReminderScheduler, episodeReminderSchedulerProvider;
export 'media_show_paths.dart';
export 'media_show_routes.dart';
export 'media_target.dart';
