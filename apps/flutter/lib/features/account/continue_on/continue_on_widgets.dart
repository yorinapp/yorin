import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/account/cloud_row.dart';
import '../../../data/account/continue_on.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_group.dart';
import '../account_controller.dart';
import '../widgets/account_widgets.dart' show isPadIdiom;
import 'continue_on_center.dart';
import 'now_playing_publisher.dart';

/// Settings › Account (approved board `docs/design/continue-on/Settings.dc.html`): "Share what I'm playing with my
/// devices" (on by default, per device; off clears this device's row) and "Show what my other devices are playing".
class ContinueOnSettingsSection extends ConsumerWidget {
  const ContinueOnSettingsSection({super.key});

  /// iOS: "iPad" on an iPad, "iPhone" on an iPhone (`ContinueOnSettingsSection`).
  static String deviceWord(BuildContext context) => switch (defaultTargetPlatform) {
    TargetPlatform.iOS => isPadIdiom(context) ? 'iPad' : 'iPhone',
    TargetPlatform.android => 'phone',
    _ => 'computer',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharing = ref.watch(nowPlayingPublisherProvider);
    final showing = ref.watch(continueOnCenterProvider).showEnabled;
    final word = deviceWord(context);
    return Column(
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: context.l10n.accountContinueOnShareFooter(word),
          children: [
            SettingsSwitchRow(
              title: context.l10n.accountShareWhatImPlaying,
              value: sharing,
              onChanged: (on) => unawaited(ref.read(nowPlayingPublisherProvider.notifier).setEnabled(on)),
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          footer: context.l10n.accountContinueOnShowFooter,
          children: [
            SettingsSwitchRow(
              title: context.l10n.accountShowWhatOthersPlay,
              value: showing,
              onChanged: (on) => unawaited(ref.read(continueOnCenterProvider.notifier).setShowEnabled(on)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Where a Continue on card leads (iOS `Handoff.Target`): a manga or novel and its chapter and page.
@immutable
class HandoffTarget {
  const HandoffTarget({
    required this.source,
    required this.url,
    required this.title,
    this.thumbnail,
    this.chapterUrl,
    this.page,
  });

  final int source;
  final String url;
  final String title;
  final String? thumbnail;
  final String? chapterUrl;
  final int? page;

  /// The target of a reading record: its source and URL from the item key, its chapter from the unit key.
  static HandoffTarget? forRecord(NowPlayingRecord record) {
    final parsed = CloudKeys.parseItem(record.itemKey);
    if (parsed == null || !parsed.manga) return null;
    return HandoffTarget(
      source: parsed.source,
      url: parsed.url,
      title: record.title ?? parsed.url,
      thumbnail: record.cover,
      chapterUrl: record.unitKey.startsWith('ch:') ? record.unitKey.substring(3) : null,
      page: record.position,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HandoffTarget &&
      other.source == source &&
      other.url == url &&
      other.title == title &&
      other.thumbnail == thumbnail &&
      other.chapterUrl == chapterUrl &&
      other.page == page;

  @override
  int get hashCode => Object.hash(source, url, title, thumbnail, chapterUrl, page);
}

/// Handoff (iOS `NSUserActivity` continuity): the platform layer advertises what is being read and receives targets
/// from nearby devices. [InAppHandoff] is the default; the integrator may provide an Apple one with a native channel.
abstract interface class Handoff {
  /// Advertises [target] as what this device is reading; null stops advertising.
  void advertise(HandoffTarget? target);

  /// Targets other devices hand to this one.
  Stream<HandoffTarget> get received;
}

/// The default: stays inside the app. It remembers what is being advertised and lets [receive] hand a target to the
/// listeners, so the Handoff switch and the opener work everywhere; a platform layer (iOS `NSUserActivity`) replaces it
/// by overriding [handoffProvider].
class InAppHandoff implements Handoff {
  final _received = StreamController<HandoffTarget>.broadcast();

  /// What this device is advertising now; null when nothing.
  HandoffTarget? advertised;

  @override
  void advertise(HandoffTarget? target) => advertised = target;

  @override
  Stream<HandoffTarget> get received => _received.stream;

  /// A target arrived from outside (a platform callback).
  void receive(HandoffTarget target) {
    if (!_received.isClosed) _received.add(target);
  }

  void dispose() => unawaited(_received.close());
}

final handoffProvider = Provider<Handoff>((ref) {
  final handoff = InAppHandoff();
  ref.onDispose(handoff.dispose);
  return handoff;
});

/// Opens a Continue on card (iOS `ContinueOnOpening`): the reader at the other device's page, or the player at its
/// position; a manga whose source is missing offers Install or Find on another source. The reader, player and
/// source pages belong to other features, so the integrator overrides [continueOnOpenerProvider].
abstract interface class ContinueOnOpener {
  Future<void> open(BuildContext context, WidgetRef ref, ContinueOnItem item);
}

final continueOnOpenerProvider = Provider<ContinueOnOpener?>((ref) => null);

/// The "Continue on" section at the top of Recents (approved board `docs/design/continue-on/Main.dc.html`): one
/// card per other device that passes the choice rules. Hidden when there are none or the account is signed out.
class ContinueOnSection extends ConsumerStatefulWidget {
  const ContinueOnSection({super.key});

  @override
  ConsumerState<ContinueOnSection> createState() => _ContinueOnSectionState();
}

class _ContinueOnSectionState extends ConsumerState<ContinueOnSection> {
  String? _opening;
  bool _visible = false;

  /// iOS `RecentsView.task { await app.continueOn.recompute() }`: each time Recents appears (first build, back to the
  /// tab, back from a pushed page) the cards are picked again with this device's latest progress and dismissals.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(ref.read(continueOnCenterProvider.notifier).recompute());
      });
    }
    _visible = visible;
  }

  Future<void> _open(ContinueOnItem item) async {
    final opener = ref.read(continueOnOpenerProvider);
    if (opener == null || _opening != null) return;
    setState(() => _opening = item.id);
    try {
      await opener.open(context, ref, item);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final signedIn = ref.watch(accountControllerProvider.select((s) => s.isSignedIn));
    final items = ref.watch(continueOnCenterProvider.select((s) => s.items));
    if (!signedIn || items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 8,
              children: [
                Text(context.l10n.accountContinueOn, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: palette.onSurface)),
                Text(context.l10n.accountFromYourOtherDevices, style: TextStyle(fontSize: 13, color: palette.secondaryText)),
              ],
            ),
          ),
        ),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: ContinueOnCardView(
              item: item,
              isOpening: _opening == item.id,
              onOpen: () => unawaited(_open(item)),
              onHide: () => unawaited(ref.read(continueOnCenterProvider.notifier).dismiss(item)),
            ),
          ),
      ],
    );
  }
}

/// One card: cover, eyebrow, title, unit and position, progress, hide (44 pt) and the play button.
class ContinueOnCardView extends ConsumerStatefulWidget {
  const ContinueOnCardView({
    super.key,
    required this.item,
    required this.isOpening,
    required this.onOpen,
    required this.onHide,
  });

  final ContinueOnItem item;
  final bool isOpening;
  final VoidCallback onOpen;
  final VoidCallback onHide;

  /// "Playing on Living room TV", or "iPad · 2 h ago".
  static String eyebrow(ContinueOnItem item, {required DateTime now, required int offset}) {
    if (item.card.isPlaying) return currentL10n().accountPlayingOn(item.deviceName);
    // `at` is on the server's clock; the device's own clock is what `ago` compares with.
    final at = item.card.record.at - offset;
    return currentL10n().accountDeviceAgo(item.deviceName, ago(at, now: now));
  }

  /// "just now", "5 min ago", "2 h ago", "3 d ago".
  static String ago(int atMs, {required DateTime now}) {
    final seconds = (now.millisecondsSinceEpoch - atMs) ~/ 1000;
    final l10n = currentL10n();
    if (seconds < 60) return l10n.accountJustNow;
    if (seconds < 3600) return l10n.accountMinAgo(seconds ~/ 60);
    if (seconds < 86400) return l10n.accountHAgo(seconds ~/ 3600);
    return l10n.accountDAgo(seconds ~/ 86400);
  }

  /// "23:41", "1:02:05".
  static String clock(int ms) {
    final total = (ms < 0 ? 0 : ms) ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }

  /// "S1 E4 · 23:41 of 24:10", "Ch. 42 · page 14 of 31".
  static String detail(NowPlayingRecord record, int position) {
    final label = record.unitLabel;
    final l10n = currentL10n();
    return [
      if (label != null && label.isNotEmpty) label,
      if (record.kind == NowPlayingKind.media)
        record.length > 0 ? l10n.accountClockOf(clock(position), clock(record.length)) : clock(position)
      else
        record.length > 0 ? l10n.accountPageOf(position + 1, record.length) : l10n.accountPage(position + 1),
    ].join(' · ');
  }

  static double fraction(NowPlayingRecord record, int position) {
    if (record.length <= 0) return 0;
    final done = record.kind == NowPlayingKind.media ? position : position + 1;
    return (done / record.length).clamp(0.0, 1.0);
  }

  /// "Watch here from 23:41", "Read here from page 14".
  static String action(NowPlayingRecord record, int position) => record.kind == NowPlayingKind.media
      ? currentL10n().accountWatchHereFrom(clock(position))
      : currentL10n().accountReadHereFrom(position + 1);

  @override
  ConsumerState<ContinueOnCardView> createState() => _ContinueOnCardViewState();
}

class _ContinueOnCardViewState extends ConsumerState<ContinueOnCardView> with SingleTickerProviderStateMixin {
  Timer? _tick;
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    // A running clock moves every second; a paused card only needs its "2 h ago" kept fresh.
    _tick = Timer.periodic(Duration(seconds: widget.item.card.isPlaying ? 1 : 60), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final offset = ref.watch(accountControllerProvider.select((s) => s.clockOffset));
    final now = DateTime.now();
    final record = widget.item.card.record;
    final position = widget.item.card.positionAt(now.millisecondsSinceEpoch + offset);
    final detail = ContinueOnCardView.detail(record, position);
    final eyebrow = ContinueOnCardView.eyebrow(widget.item, now: now, offset: offset);
    final background = palette.card(dark: context.isDark);
    final accent = palette.readableAccent(background);
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final playing = widget.item.card.isPlaying;
    final card = Semantics(
      button: true,
      label: '$eyebrow, ${record.title ?? ''}, $detail',
      hint: ContinueOnCardView.action(record, position),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: widget.onOpen,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(14)),
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 60,
                    child: Stack(
                      children: [
                        CoverImage(url: record.cover),
                        if (widget.isOpening) const Positioned.fill(child: Center(child: CupertinoActivityIndicator())),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 44),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (playing) ...[
                                FadeTransition(
                                  opacity: reduceMotion
                                      ? const AlwaysStoppedAnimation(1)
                                      : Tween(begin: 1.0, end: 0.35).animate(_pulse),
                                  child: Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Icon(CupertinoIcons.device_desktop, size: 12, color: playing ? accent : palette.secondaryText),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  eyebrow,
                                  maxLines: 2,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: playing ? accent : palette.secondaryText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            record.title ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.onSurface),
                          ),
                          const SizedBox(height: 4),
                          Text(detail, maxLines: 2, style: TextStyle(fontSize: 13, color: palette.secondaryText)),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: SizedBox(
                              height: 4,
                              child: Stack(
                                children: [
                                  Container(color: palette.onSurface.withValues(alpha: 0.12)),
                                  FractionallySizedBox(
                                    widthFactor: ContinueOnCardView.fraction(record, position),
                                    child: Container(color: palette.primary),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
                  child: Icon(CupertinoIcons.play_fill, size: 14, color: palette.onPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Stack(
      children: [
        card,
        Positioned(
          top: 2,
          right: 2,
          child: Semantics(
            button: true,
            label: context.l10n.accountHide,
            hint: context.l10n.accountHideHint(widget.item.deviceName),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onHide,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(CupertinoIcons.xmark, size: 13, color: palette.secondaryText),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
