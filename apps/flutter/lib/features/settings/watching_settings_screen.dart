/// Settings > Watching (iOS `WatchingSettingsView`): player defaults, playback flow, audio and subtitles, offline
/// storage, quality and data, the Stremio add-ons' torrents and TorBox, and Discover. The sections are in
/// `watching_player_section.dart`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import 'watching_player_section.dart';

class WatchingSettingsScreen extends StatelessWidget {
  const WatchingSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const WatchingSettingsPage();
}
