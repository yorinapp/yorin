import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/widgets/ios_type.dart';
import '../../design/widgets/source_label.dart';
import '../../domain/media/watch_source.dart';
import 'player_glass.dart';

const playerWhite = Color(0xFFFFFFFF);

/// White text at [opacity], in an iOS type style.
TextStyle playerText(TextStyle base, {double opacity = 1, FontWeight? weight, bool tabular = false}) {
  var style = base.copyWith(color: playerWhite.withValues(alpha: opacity), decoration: TextDecoration.none);
  if (weight != null) style = style.copyWith(fontWeight: weight);
  return tabular ? style.tabular : style;
}

/// A tap target with a selection haptic, no highlight (the player draws its own states).
class PlayerTap extends StatelessWidget {
  const PlayerTap({super.key, required this.onTap, required this.child, this.haptic = true, this.label});

  final VoidCallback? onTap;
  final Widget child;
  final bool haptic;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tap = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap == null
          ? null
          : () {
              if (haptic) HapticFeedback.selectionClick();
              onTap!();
            },
      child: child,
    );
    if (label == null) return tap;
    return Semantics(button: true, label: label, excludeSemantics: true, child: tap);
  }
}

/// iOS `PlayerChoiceRow`: a row with a check mark for the current choice.
class PlayerChoiceRow extends StatelessWidget {
  const PlayerChoiceRow({
    super.key,
    required this.title,
    this.detail,
    required this.selected,
    required this.onTap,
    this.kind,
    this.iconUrl,
  });

  final String title;
  final String? detail;
  final bool selected;

  /// A source's kind and icon: the row shows them as everywhere else (`SourceLabel`).
  final WatchSourceKind? kind;
  final String? iconUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PlayerTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
        decoration: BoxDecoration(
          color: playerWhite.withValues(alpha: selected ? 0.14 : 0.06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 2, children: [
              if (kind != null)
                SourceLabel(
                  name: title,
                  kind: kind,
                  iconUrl: iconUrl,
                  onDark: true,
                  textStyle: playerText(IosType.body, weight: selected ? FontWeight.w600 : FontWeight.w400),
                )
              else
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: playerText(IosType.body, weight: selected ? FontWeight.w600 : FontWeight.w400),
                ),
              if (detail != null && detail!.isNotEmpty)
                Text(detail!, style: playerText(IosType.caption, opacity: 0.6)),
            ]),
          ),
          if (selected) const Icon(CupertinoIcons.checkmark, size: 16, color: playerWhite),
        ]),
      ),
    );
  }
}

/// iOS `PlayerSectionHeader`: a small uppercase caption.
class PlayerSectionHeader extends StatelessWidget {
  const PlayerSectionHeader(this.title, {super.key, this.source});

  final String title;

  /// The source the section lists: its icon and kind show beside the name.
  final WatchSourceInfo? source;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: source == null
              ? Text(title.toUpperCase(), style: playerText(IosType.caption, opacity: 0.55, weight: FontWeight.w600))
              : Semantics(
                  header: true,
                  label: WatchSourceKind.spoken(name: title, kind: source!.kind),
                  excludeSemantics: true,
                  child: SourceLabel(
                    name: title,
                    kind: source!.kind,
                    iconUrl: source!.iconUrl,
                    onDark: true,
                    textStyle: playerText(IosType.subheadline, opacity: 0.8, weight: FontWeight.w600),
                  ),
                ),
        ),
      );
}

/// A small group title inside the Subtitles section.
class PlayerSubheader extends StatelessWidget {
  const PlayerSubheader({super.key, required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            Icon(icon, size: 14, color: playerWhite.withValues(alpha: 0.7)),
            Text(title, style: playerText(IosType.footnote, opacity: 0.7, weight: FontWeight.w600)),
          ]),
        ),
      );
}

/// The capsule button in panels ("Search online", "Load file...").
class PlayerPanelButton extends StatelessWidget {
  const PlayerPanelButton({super.key, required this.title, required this.icon, required this.onTap, this.highlighted = false});

  final String title;
  final IconData icon;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => PlayerTap(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: playerWhite.withValues(alpha: highlighted ? 0.3 : 0.1),
            borderRadius: BorderRadius.circular(100),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 6, children: [
            Icon(icon, size: 16, color: playerWhite),
            Flexible(
              child: Text(title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: playerText(IosType.subheadline, weight: FontWeight.w600)),
            ),
          ]),
        ),
      );
}

/// A chip in a panel's grid (speed presets, sleep minutes).
class PlayerChip extends StatelessWidget {
  const PlayerChip({super.key, required this.title, required this.selected, required this.onTap});

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PlayerTap(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: playerWhite.withValues(alpha: selected ? 0.3 : 0.08),
            borderRadius: BorderRadius.circular(100),
          ),
          child: Text(title, style: playerText(IosType.subheadline, weight: FontWeight.w600)),
        ),
      );
}

/// A grouped row with a trailing value and chevron (panel navigation).
class PlayerNavRow extends StatelessWidget {
  const PlayerNavRow({super.key, required this.title, required this.icon, this.value, required this.onTap});

  final String title;
  final IconData icon;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PlayerTap(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
          decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
          child: Row(spacing: 8, children: [
            Icon(icon, size: 18, color: playerWhite),
            Expanded(child: Text(title, style: playerText(IosType.body))),
            if (value != null) Text(value!, style: playerText(IosType.body, opacity: 0.6, tabular: true)),
            Icon(CupertinoIcons.chevron_right, size: 13, color: playerWhite.withValues(alpha: 0.5)),
          ]),
        ),
      );
}

/// A switch row in a panel.
class PlayerSwitchRow extends StatelessWidget {
  const PlayerSwitchRow({super.key, required this.title, this.detail, required this.value, required this.onChanged});

  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
              Text(title, style: playerText(IosType.body)),
              if (detail != null) Text(detail!, style: playerText(IosType.caption, opacity: 0.6)),
            ]),
          ),
          // The sheet is `.tint(.white)`: an on switch has a white track.
          CupertinoSwitch(value: value, activeTrackColor: playerWhite, onChanged: onChanged),
        ]),
      );
}

/// A segmented choice (double-tap step, skip modes, watched threshold).
class PlayerSegmented<T extends Object> extends StatelessWidget {
  const PlayerSegmented({super.key, required this.values, required this.selected, required this.label, required this.onChanged});

  final List<T> values;
  final T selected;
  final String Function(T value) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => CupertinoSlidingSegmentedControl<T>(
        groupValue: selected,
        thumbColor: playerWhite.withValues(alpha: 0.28),
        backgroundColor: playerWhite.withValues(alpha: 0.1),
        children: {
          for (final v in values) v: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(label(v), style: playerText(IosType.footnote, weight: FontWeight.w600))),
        },
        onValueChanged: (v) {
          if (v != null) onChanged(v);
        },
      );
}

/// The slider with a leading and a trailing icon (speed, subtitle size).
class PlayerSlider extends StatelessWidget {
  const PlayerSlider({super.key, required this.value, required this.min, required this.max, this.divisions, required this.onChanged});

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => CupertinoSlider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        activeColor: playerWhite,
        thumbColor: playerWhite,
        onChanged: onChanged,
      );
}

/// iOS `ReaderToast`: a glass capsule with one line.
class PlayerToast extends StatelessWidget {
  const PlayerToast({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: PlayerGlass(
          tint: 0.55,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(message, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: playerText(IosType.subheadline)),
        ),
      );
}

/// A glass rounded card (up next, dead end, cellular).
class PlayerCard extends StatelessWidget {
  const PlayerCard({super.key, required this.child, this.radius = 22, this.padding = const EdgeInsets.all(22), this.maxWidth = 360});

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: PlayerGlass(tint: 0.55, radius: radius, padding: padding, child: child),
      );
}

/// A filled white button (Try again, Play now).
class PlayerFilledButton extends StatelessWidget {
  const PlayerFilledButton({super.key, required this.title, required this.onTap, this.compact = false});

  final String title;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => PlayerTap(
        onTap: onTap,
        label: title,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 18, vertical: compact ? 7 : 10),
          decoration: BoxDecoration(color: playerWhite, borderRadius: BorderRadius.circular(100)),
          child: Text(title, style: const TextStyle(color: Color(0xFF000000), fontSize: 15, fontWeight: FontWeight.w600, decoration: TextDecoration.none)),
        ),
      );
}

/// An outlined translucent button (Cancel, Close).
class PlayerPlainButton extends StatelessWidget {
  const PlayerPlainButton({super.key, required this.title, required this.onTap, this.compact = false});

  final String title;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => PlayerTap(
        onTap: onTap,
        label: title,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 18, vertical: compact ? 7 : 10),
          decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(100)),
          child: Text(title, style: playerText(IosType.subheadline, weight: FontWeight.w600)),
        ),
      );
}

/// SF Symbol `server.rack` (the Sources button), which CupertinoIcons lack: three stacked rounded slots, each with
/// two status dots on the left, drawn in [color] at the size of an icon of [size].
class ServerRackGlyph extends StatelessWidget {
  const ServerRackGlyph({super.key, this.size = 19, this.color = playerWhite});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _ServerRackPainter(color)),
      );
}

class _ServerRackPainter extends CustomPainter {
  _ServerRackPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = w * 0.075;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final dot = Paint()..color = color;
    final left = w * 0.06;
    final right = w * 0.94;
    final slot = w * 0.25;
    final top = (size.height - slot * 3) / 2;
    for (var i = 0; i < 3; i++) {
      final y = top + slot * i;
      final rect = Rect.fromLTRB(left, y, right, y + slot);
      canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(stroke / 2), Radius.circular(w * 0.06)), line);
      for (final x in [0.2, 0.33]) {
        canvas.drawCircle(Offset(w * x, y + slot / 2), w * 0.045, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_ServerRackPainter old) => old.color != color;
}

/// SF Symbols `rectangle.arrowtriangle.2.inward` / `.outward` (the fit and fill buttons), which CupertinoIcons lack:
/// a rounded frame with a solid triangle on each side pointing in (fit) or out (fill).
class FitGlyph extends StatelessWidget {
  const FitGlyph({super.key, required this.inward, this.size = 19, this.color = playerWhite});

  final bool inward;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size * 1.2,
        height: size,
        child: CustomPaint(painter: _FitPainter(inward: inward, color: color)),
      );
}

class _FitPainter extends CustomPainter {
  _FitPainter({required this.inward, required this.color});

  final bool inward;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = h * 0.09;
    final frame = Rect.fromLTRB(stroke / 2, h * 0.14, w - stroke / 2, h * 0.86);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, Radius.circular(h * 0.14)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    final fill = Paint()..color = color;
    final mid = h / 2;
    final t = h * 0.2;
    final l1 = w * 0.18;
    final l2 = w * 0.38;
    Path triangle(double base, double tip) => Path()
      ..moveTo(base, mid - t)
      ..lineTo(tip, mid)
      ..lineTo(base, mid + t)
      ..close();
    if (inward) {
      canvas.drawPath(triangle(l1, l2), fill);
      canvas.drawPath(triangle(w - l1, w - l2), fill);
    } else {
      canvas.drawPath(triangle(l2, l1), fill);
      canvas.drawPath(triangle(w - l2, w - l1), fill);
    }
  }

  @override
  bool shouldRepaint(_FitPainter old) => old.inward != inward || old.color != color;
}
