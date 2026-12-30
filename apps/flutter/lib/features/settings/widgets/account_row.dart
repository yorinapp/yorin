import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../l10n/l10n.dart';

/// The account row at the top of Settings, as the Apple Account row in iOS Settings (`AccountSettingsRow`). The
/// plain build has no account backend yet, so it shows the signed-out state.
class AccountRow extends StatelessWidget {
  const AccountRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoListTile(
      backgroundColor: palette.surface,
      backgroundColorActivated: palette.onSurface.withValues(alpha: 0.08),
      padding: const EdgeInsets.fromLTRB(20, 10, 14, 10),
      leadingSize: 58,
      leadingToTitle: 14,
      leading: ExcludeSemantics(
        child: Container(
          width: 58,
          height: 58,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF7D7AFF), CupertinoColors.systemIndigo],
            ),
          ),
          alignment: Alignment.center,
          child: const Icon(CupertinoIcons.person_fill, size: 34, color: Color(0xFFFFFFFF)),
        ),
      ),
      title: Text(
        context.l10n.settingsYorinAccount,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: palette.onSurface),
      ),
      subtitle: Text(context.l10n.settingsAccountNotSignedIn, style: TextStyle(fontSize: 15, color: palette.secondaryText)),
      trailing: const CupertinoListTileChevron(),
      onTap: onTap,
    );
  }
}
