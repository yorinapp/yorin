/// Searches a tracker to link a title, as J2K's tracker search (iOS `TrackSearchView`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracker_models.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import 'tracking_widgets.dart';
import '../../design/widgets/bottom_inset.dart';

/// Opens the search for [tracker]; the picked result, or null.
Future<TrackerMedia?> showTrackerSearch(
  BuildContext context, {
  required TrackerId tracker,
  required String initialQuery,
  bool novel = false,
}) =>
    showTrackerSheet<TrackerMedia>(
      context,
      (sheet) => TrackerSearchSheet(tracker: tracker, initialQuery: initialQuery, novel: novel),
    );

class TrackerSearchSheet extends ConsumerStatefulWidget {
  const TrackerSearchSheet({super.key, required this.tracker, required this.initialQuery, this.novel = false});

  final TrackerId tracker;
  final String initialQuery;
  final bool novel;

  @override
  ConsumerState<TrackerSearchSheet> createState() => _TrackerSearchSheetState();
}

class _TrackerSearchSheetState extends ConsumerState<TrackerSearchSheet> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialQuery);
  List<TrackerMedia> _results = const [];
  bool _loading = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    setState(() => _loading = true);
    try {
      final results = await ref.read(trackingManagerProvider.notifier).search(query, widget.tracker, novel: widget.novel);
      if (!mounted) return;
      setState(() {
        _results = results;
        _message = results.isEmpty ? context.l10n.trackingNoResults : null;
      });
    } on TrackerException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } on Object catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      children: [
        TrackerSheetBar(
          title: context.l10n.trackingSearchTracker(widget.tracker.title),
          leading: TrackerTextButton(context.l10n.commonCancel, () => Navigator.of(context).pop()),
        ),
        SearchFieldRow(
          controller: _controller,
          placeholder: context.l10n.trackingSearchTitlePlaceholder,
          onSubmitted: (_) => _search(),
        ),
        Expanded(
          child: _loading
              ? const LoadingView()
              : _results.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(Spacing.xl),
                        child: Text(
                          _message ?? '',
                          textAlign: TextAlign.center,
                          style: IosType.body.copyWith(color: palette.secondaryText),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: Spacing.s).plusBottomInset(context),
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => Padding(
                        padding: const EdgeInsets.only(left: Spacing.l + 52 + Spacing.m),
                        child: Container(height: 0.5, color: palette.separator),
                      ),
                      itemBuilder: (context, index) => _ResultRow(
                        media: _results[index],
                        onTap: () => Navigator.of(context).pop(_results[index]),
                      ),
                    ),
        ),
      ],
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.media, required this.onTap});

  final TrackerMedia media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 52, child: CoverImage(url: media.cover, radius: 4)),
            const SizedBox(width: Spacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(media.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 4),
                  if (media.detailLine.isNotEmpty)
                    Text(media.detailLine, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
