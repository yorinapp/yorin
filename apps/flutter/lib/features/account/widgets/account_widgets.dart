import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../../../data/account/account_models.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../habits/habit_dates.dart' show HabitDates;
import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_icon.dart';
import '../../../design/widgets/yorin_alert.dart';

/// A round profile picture, or the initial (iOS `AccountAvatar`).
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.url, required this.name, this.size = 40});

  final String? url;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final initial = Container(
      color: palette.primary.withValues(alpha: 0.18),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(),
        style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w600, color: palette.primary),
      ),
    );
    final link = url;
    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: link == null || link.isEmpty
              ? initial
              : CachedNetworkImage(
                  imageUrl: link,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => initial,
                  errorWidget: (_, _, _) => initial,
                ),
        ),
      ),
    );
  }
}

/// The card the iOS screens draw with `.themedCard(padding:)`.
class AccountCard extends StatelessWidget {
  const AccountCard({super.key, required this.child, this.padding = 18});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 20, vertical: Spacing.s),
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: context.palette.card(dark: context.isDark),
      borderRadius: BorderRadius.circular(Radii.card),
    ),
    child: child,
  );
}

/// The iOS `.borderedProminent` button: the theme colour, a spinner while busy. The default is
/// `.controlSize(.large)` with `.buttonBorderShape(.roundedRectangle(radius: 12))`: 52 pt tall (as the backup page
/// measured it), the label in body semibold.
class ProminentButton extends StatelessWidget {
  const ProminentButton({
    super.key,
    required this.title,
    required this.onPressed,
    this.busy = false,
    this.expand = true,
    this.small = false,
    this.regular = false,
    this.capsule = false,
  });

  final String title;
  final VoidCallback? onPressed;
  final bool busy;
  final bool expand;
  final bool small;

  /// A large button without `.buttonBorderShape`: iOS 26 draws it as a capsule.
  final bool capsule;

  /// The default control size (`.borderedProminent` with no `.controlSize`): a capsule about 34 high with the
  /// label in the regular body font, as opposed to the large, semibold one.
  final bool regular;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onPressed != null && !busy;
    final (horizontal, vertical, height) = small
        ? (12.0, 4.0, 28.0)
        : regular
        ? (14.0, 7.0, 34.0)
        : (16.0, 15.0, 52.0);
    final button = CupertinoButton(
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
      minimumSize: Size(height, height),
      color: palette.primary,
      disabledColor: palette.primary.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(small || regular || capsule ? 100 : Radii.button),
      onPressed: enabled ? onPressed : null,
      child: busy
          ? CupertinoActivityIndicator(color: palette.onPrimary)
          : Text(
              title,
              style: TextStyle(
                color: palette.onPrimary,
                fontWeight: regular ? FontWeight.w400 : FontWeight.w600,
                fontSize: small ? 15 : 17,
              ),
            ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// The iOS `.bordered` button: a light fill of the theme colour.
class TintedButton extends StatelessWidget {
  const TintedButton({super.key, required this.title, required this.onPressed, this.destructive = false});

  final String title;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = destructive ? CupertinoColors.systemRed : palette.readableAccent(palette.background);
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      minimumSize: const Size(28, 28),
      color: color.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(100),
      onPressed: onPressed,
      child: Text(
        title,
        style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 15),
      ),
    );
  }
}

/// A red count, as on iOS Settings rows and app icons.
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count, this.color});

  final int count;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.l10n.accountNewCount(count),
    excludeSemantics: true,
    child: Container(
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color ?? CupertinoColors.systemRed, borderRadius: BorderRadius.circular(12)),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 15,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

/// The Friends row's count (iOS AccountSettingsView): `.font(.footnote.weight(.semibold).monospacedDigit())`, 7 pt
/// across and 2 pt down, on a capsule of the theme colour in `palette.onPrimary`.
class FriendsBadge extends StatelessWidget {
  const FriendsBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      label: '$count',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
        child: Text(
          '$count',
          style: TextStyle(
            color: palette.onPrimary,
            fontSize: 13,
            height: 18 / 13,
            letterSpacing: -0.08,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// `Int.formatted()` in English: "1,234".
String groupedCount(int value) {
  final digits = value.abs().toString();
  final out = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// The friend code with a copy button.
class FriendCodeChip extends StatefulWidget {
  const FriendCodeChip({super.key, required this.code});
  final String code;

  @override
  State<FriendCodeChip> createState() => _FriendCodeChipState();
}

class _FriendCodeChipState extends State<FriendCodeChip> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: context.l10n.accountFriendCodeLabel(widget.code.split('').join(' ')),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          Clipboard.setData(ClipboardData(text: widget.code));
          HapticFeedback.lightImpact();
          setState(() => _copied = true);
          _reset?.cancel();
          _reset = Timer(const Duration(milliseconds: 1500), () {
            if (mounted) setState(() => _copied = false);
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: palette.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(100),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.l10n.accountFriendCode, style: TextStyle(fontSize: 12, color: palette.secondaryText)),
              const SizedBox(width: 8),
              Text(
                widget.code,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Menlo',
                  fontFamilyFallback: const ['Courier', 'monospace'],
                  color: palette.onSurface,
                ),
              ),
              const SizedBox(width: 8),
              Icon(_copied ? CupertinoIcons.checkmark : CupertinoIcons.doc_on_doc, size: 14, color: palette.primary),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small brand-neutral mark for each provider.
class ProviderMark extends StatelessWidget {
  const ProviderMark({super.key, required this.google});
  final bool google;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: google ? const Color(0xFF4285F5) : const Color(0xFF5966F2),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        google ? 'G' : 'D',
        // `.system(size: 15, weight: .bold, design: .rounded)`.
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          fontFamily: roundedSystemFontFamily,
          color: Color(0xFFFFFFFF),
        ),
      ),
    ),
  );
}

/// The symbol for a device's platform (iOS `AccountPlatform.systemImage`: `iphone`, `smartphone`, `tv`,
/// `desktopcomputer`). CupertinoIcons has no generic `smartphone`: [AccountDeviceIcon] draws it with
/// [AccountSmartphoneGlyph], and this is the fallback where only an [IconData] fits.
IconData accountPlatformIcon(AccountPlatform? platform) => switch (platform) {
  AccountPlatform.ios => CupertinoIcons.device_phone_portrait,
  AccountPlatform.android => CupertinoIcons.device_phone_portrait,
  AccountPlatform.tv => CupertinoIcons.tv,
  AccountPlatform.desktop => CupertinoIcons.desktopcomputer,
  null => CupertinoIcons.question_square,
};

/// "just now", "2 min ago", "3 hr ago", "5 days ago" (iOS `.relative(presentation: .numeric, unitsStyle:
/// .abbreviated)`).
String accountAgo(DateTime date, {DateTime? now}) {
  final l10n = currentL10n();
  final seconds = (now ?? DateTime.now()).difference(date).inSeconds;
  if (seconds < 60) return l10n.accountJustNow;
  final minutes = seconds ~/ 60;
  if (minutes < 60) return l10n.accountAgoMin(minutes);
  final hours = minutes ~/ 60;
  if (hours < 24) return l10n.accountAgoHr(hours);
  final days = hours ~/ 24;
  if (days < 7) return l10n.accountAgoDays(days);
  final weeks = days ~/ 7;
  if (days < 30) return l10n.accountAgoWk(weeks);
  final months = days ~/ 30;
  if (days < 365) return l10n.accountAgoMo(months);
  final years = days ~/ 365;
  return l10n.accountAgoYr(years);
}

/// iOS `.relative(presentation: .named)`: "now", "yesterday", "2 hours ago".
String accountNamedAgo(DateTime date, {DateTime? now}) {
  final l10n = currentL10n();
  final seconds = (now ?? DateTime.now()).difference(date).inSeconds;
  if (seconds < 60) return l10n.accountNow;
  final minutes = seconds ~/ 60;
  if (minutes < 60) return l10n.accountMinutesAgo(minutes);
  final hours = minutes ~/ 60;
  if (hours < 24) return l10n.accountHoursAgo(hours);
  final days = hours ~/ 24;
  if (days == 1) return l10n.accountYesterday;
  if (days < 7) return l10n.accountDaysAgo(days);
  final weeks = days ~/ 7;
  if (days < 30) return weeks == 1 ? l10n.accountLastWeek : l10n.accountWeeksAgo(weeks);
  final months = days ~/ 30;
  if (days < 365) return months == 1 ? l10n.accountLastMonth : l10n.accountMonthsAgo(months);
  final years = days ~/ 365;
  return years == 1 ? l10n.accountLastYear : l10n.accountYearsAgo(years);
}

/// A one-button alert with [message].
Future<void> showAccountError(BuildContext context, String message, {String? title}) =>
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => YorinAlertDialog(
        title: Text(title ?? context.l10n.accountSomethingWentWrong),
        // No message: only the title and OK, as SwiftUI's `.alert(title)` without one.
        content: message.isEmpty ? null : Text(message),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.commonOk),
          ),
        ],
      ),
    );

/// The mark inside an SF `icloud` symbol: `checkmark.icloud.fill`, `exclamationmark.icloud.fill`,
/// `arrow.triangle.2.circlepath.icloud.fill`, `icloud.slash(.fill)`, or the plain cloud.
enum CloudMark { none, check, exclamation, sync, slash }

/// An SF `icloud` symbol drawn from CupertinoIcons (which has no iCloud glyphs): the cloud with its mark cut out in
/// [cutout] (the surface behind it), pulsing while [pulsing].
class CloudSymbol extends StatelessWidget {
  const CloudSymbol({
    super.key,
    this.mark = CloudMark.none,
    required this.size,
    required this.color,
    this.filled = true,
    this.cutout,
    this.pulsing = false,
  });

  final CloudMark mark;
  final double size;
  final Color color;
  final bool filled;
  final Color? cutout;
  final bool pulsing;

  @override
  Widget build(BuildContext context) {
    final cutout = this.cutout ?? context.palette.card(dark: context.isDark);
    final inner = switch (mark) {
      CloudMark.check => CupertinoIcons.checkmark_alt,
      CloudMark.exclamation => CupertinoIcons.exclamationmark,
      CloudMark.sync => CupertinoIcons.arrow_2_circlepath,
      _ => null,
    };
    return ExcludeSemantics(
      child: SymbolPulse(
        active: pulsing,
        child: SizedBox(
          width: size * 1.25,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(filled ? CupertinoIcons.cloud_fill : CupertinoIcons.cloud, size: size, color: color),
              if (inner != null)
                Padding(
                  padding: EdgeInsets.only(top: size * 0.12),
                  child: Icon(inner, size: size * 0.42, color: filled ? cutout : color),
                ),
              if (mark == CloudMark.slash)
                Transform.rotate(
                  angle: -0.79,
                  child: Container(
                    width: size * 1.05,
                    height: size * 0.085,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(size),
                      border: Border.symmetric(
                        horizontal: BorderSide(color: cutout, width: size * 0.03),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// SwiftUI's `.symbolEffect(.pulse, isActive:)`: the child fades in and out while [active].
class SymbolPulse extends StatefulWidget {
  const SymbolPulse({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<SymbolPulse> createState() => _SymbolPulseState();
}

class _SymbolPulseState extends State<SymbolPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) unawaited(_pulse.repeat(reverse: true));
  }

  @override
  void didUpdateWidget(SymbolPulse old) {
    super.didUpdateWidget(old);
    if (widget.active && !_pulse.isAnimating) {
      unawaited(_pulse.repeat(reverse: true));
    } else if (!widget.active && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _pulse,
    builder: (context, child) => Opacity(opacity: 1 - _pulse.value * 0.6, child: child),
    child: widget.child,
  );
}

/// UIKit's `userInterfaceIdiom == .pad`: an iOS device whose screen (not the window, which Split View narrows) is at
/// least 600 points on its short side.
bool isPadIdiom(BuildContext context) {
  if (defaultTargetPlatform != TargetPlatform.iOS) return false;
  final display = View.of(context).display;
  return (display.size / display.devicePixelRatio).shortestSide >= 600;
}

/// `date.formatted(date: .abbreviated, time: .shortened)` in the en-GB style the app uses: "13 Nov 2026 at 18:04".
String accountDateTime(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return currentL10n().accountDateTime(date.day, HabitDates.monthShort(date.month), '${date.year}', '${two(date.hour)}:${two(date.minute)}');
}

/// SF `smartphone` in white, for the Android device icon: a rounded slab with a thin speaker slot and no home button,
/// unlike `iphone` ([CupertinoIcons.device_phone_portrait]).
class AccountSmartphoneGlyph extends StatelessWidget {
  const AccountSmartphoneGlyph({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _SmartphonePainter());
}

class _SmartphonePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final body = Rect.fromCenter(center: size.center(Offset.zero), width: s * 0.56, height: s * 0.92);
    final stroke = s * 0.09;
    final paint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawRRect(RRect.fromRectAndRadius(body.deflate(stroke / 2), Radius.circular(s * 0.12)), paint);
    final slot = Rect.fromCenter(
      center: Offset(body.center.dx, body.top + s * 0.13),
      width: s * 0.16,
      height: stroke * 0.8,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(slot, Radius.circular(stroke)), paint..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_SmartphonePainter oldDelegate) => false;
}

/// A device's platform as a grey `SettingsIcon` (iOS `DeviceRow`).
class AccountDeviceIcon extends StatelessWidget {
  const AccountDeviceIcon({super.key, required this.platform});
  final AccountPlatform? platform;

  @override
  Widget build(BuildContext context) => SettingsIcon(
    icon: accountPlatformIcon(platform),
    color: CupertinoColors.systemGrey,
    glyph: platform == AccountPlatform.android ? const AccountSmartphoneGlyph() : null,
  );
}

/// A row of the account pages' `Form` sections (`.themedRows()`): an optional leading view, [spacing] to a title with
/// an optional subtitle, and an optional trailing view, on the settings card colour with the systemGrey4 pressed
/// highlight. A tappable row is its own VoiceOver button, as a SwiftUI `Button` row is. The hairline above it starts at
/// the text, as a List row's separator does.
class AccountListRow extends StatelessWidget implements SettingsSeparatorInset {
  const AccountListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.leadingWidth = 0,
    this.spacing = 12,
    this.trailing,
    this.onTap,
    this.minHeight = SettingsMetrics.rowHeight,
    this.identifier,
  });

  /// The accessibility identifier (SwiftUI `.accessibilityIdentifier`).
  final String? identifier;

  /// Usually a [Text]; a plain string is drawn in the body style.
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;

  /// The leading view's width, for where the separator starts.
  final double leadingWidth;
  final double spacing;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double minHeight;

  @override
  double get separatorInset => SettingsMetrics.inset + (leading == null ? 0 : leadingWidth + spacing);

  @override
  Widget build(BuildContext context) {
    final label = subtitle == null
        ? title
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [title, const SizedBox(height: 1), subtitle!],
          );
    final row = SettingsRowBody(
      minHeight: minHeight,
      onTap: onTap,
      identifier: identifier,
      child: Row(
        children: [
          if (leading != null) ...[leading!, SizedBox(width: spacing)],
          Expanded(child: label),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
    // A row without an action is still one element (SwiftUI merges a row's texts).
    return onTap == null ? Semantics(container: true, identifier: identifier, child: row) : row;
  }
}

/// A `Button` row's tint inside a `Form` (ThemedRoot's `.tint(palette.primary)`, kept readable on the card): what a
/// label marked `.foregroundStyle(.primary)` resolves to inside the button.
Color buttonRowTint(BuildContext context) => context.palette.readableAccent(settingsCardColor(context));

/// The tint's hierarchical `.secondary` level (SwiftUI draws it at 50 % opacity): a button row's subtitle or detail.
Color buttonRowSecondaryTint(BuildContext context) => buttonRowTint(context).withValues(alpha: 0.5);

/// The body text of an [AccountListRow] title (17 pt, as a List row's).
TextStyle accountRowTitleStyle(BuildContext context, {Color? color, FontWeight? weight}) => CupertinoTheme.of(context)
    .textTheme
    .textStyle
    .copyWith(
      fontSize: 17,
      height: 22 / 17,
      letterSpacing: -0.43,
      fontWeight: weight,
      color: color ?? context.palette.onSurface,
    );

/// The caption under an [AccountListRow] title (12 pt secondary).
TextStyle accountRowCaptionStyle(BuildContext context, {Color? color, FontWeight? weight}) =>
    CupertinoTheme.of(context).textTheme.textStyle.copyWith(
      fontSize: 12,
      height: 16 / 12,
      letterSpacing: 0,
      fontWeight: weight,
      color: color ?? CupertinoColors.secondaryLabel.resolveFrom(context),
    );
