import 'package:cupertino_ui/cupertino_ui.dart';

import '../reader/reader_settings_screen.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// Opens Settings › Reader on the Settings tab's stack.
Future<void> openReaderSettings(BuildContext context) =>
    pushSettingsPage(context, context.l10n.settingsSectionReader, const ReaderSettingsScreen());
