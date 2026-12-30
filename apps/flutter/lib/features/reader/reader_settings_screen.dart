import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../settings/widgets/settings_page.dart';
import 'reader_android_section.dart';
import 'reader_settings_sheet.dart';

/// Settings › Reader (iOS `ReaderSettingsView`, the page of `settings-reader-*.png`): General, Paged and Long strip,
/// then the zoom, display, auto-scroll and filter defaults the reader's settings sheet shares. Every change is
/// stored as it is made.
class ReaderSettingsScreen extends ConsumerWidget {
  const ReaderSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsPage(
        title: context.l10n.readerTitle,
        children: [...readerGeneralSections(context, ref), ...readerDisplaySettingsSections(context, ref), ...readerAndroidSections(context, ref)],
      );
}
