/// The picker's filter chips, group toggle and group search (port of `App/Media/StreamPickerViews.swift`). Each takes
/// `onDark` for the player's glass panel.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../domain/media/stream_picker.dart';
import '../../l10n/l10n.dart';

/// Quality, language, type and Sub/Dub chips, each facet only when the loaded streams differ in it. One scrolling row.
class StreamFilterBar extends StatelessWidget {
  const StreamFilterBar({
    super.key,
    required this.facets,
    required this.selection,
    required this.onChanged,
    this.onDark = false,
  });

  final PickerFacets facets;
  final PickerSelection selection;
  final ValueChanged<PickerSelection> onChanged;
  final bool onDark;

  static Set<T> _toggle<T>(Set<T> set, T value) => set.contains(value) ? ({...set}..remove(value)) : {...set, value};

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          for (final v in facets.qualities)
            _Chip(
              v.title,
              on: selection.qualities.contains(v),
              onDark: onDark,
              toggle: () => onChanged(selection.copyWith(qualities: _toggle(selection.qualities, v))),
            ),
          for (final v in facets.versions)
            _Chip(
              v.title,
              on: selection.versions.contains(v),
              onDark: onDark,
              toggle: () => onChanged(selection.copyWith(versions: _toggle(selection.versions, v))),
            ),
          for (final v in facets.kinds)
            _Chip(
              v.title,
              on: selection.kinds.contains(v),
              onDark: onDark,
              toggle: () => onChanged(selection.copyWith(kinds: _toggle(selection.kinds, v))),
            ),
          for (final v in facets.languages)
            _Chip(
              v,
              on: selection.languages.contains(v),
              onDark: onDark,
              toggle: () => onChanged(selection.copyWith(languages: _toggle(selection.languages, v))),
            ),
          if (!selection.isEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(PickerSelection()),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Text(
                  context.l10n.mediaClear,
                  style: IosType.caption.semibold.copyWith(
                    color: onDark ? const Color(0xCCFFFFFF) : context.palette.secondaryText,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.title, {required this.on, required this.onDark, required this.toggle});

  final String title;
  final bool on;
  final bool onDark;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final base = onDark ? const Color(0xFFFFFFFF) : palette.onSurface;
    final fill = on ? (onDark ? const Color(0xFFFFFFFF) : palette.primary) : base.withValues(alpha: 0.1);
    final text = on ? (onDark ? const Color(0xFF000000) : palette.onPrimary) : base;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: on,
        label: title,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            toggle();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
            child: Text(title, style: IosType.caption.semibold.copyWith(color: text)),
          ),
        ),
      ),
    );
  }
}

/// "Show all N" / "Show fewer" under a group.
class StreamGroupToggle extends StatelessWidget {
  const StreamGroupToggle({super.key, required this.expanded, required this.count, required this.toggle, this.onDark = false});

  final bool expanded;
  final int count;
  final bool onDark;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      HapticFeedback.selectionClick();
      toggle();
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s),
      child: Text(
        expanded ? context.l10n.mediaShowFewer : context.l10n.mediaShowAllCount(count),
        style: IosType.subheadline.semibold.copyWith(
          color: onDark ? const Color(0xD9FFFFFF) : context.palette.primary,
        ),
      ),
    ),
  );
}

/// A group's search field (groups with more than [StreamPicker.searchThreshold] streams, expanded).
class StreamGroupSearch extends StatefulWidget {
  const StreamGroupSearch({super.key, required this.query, required this.onChanged, this.onDark = false});

  final String query;
  final ValueChanged<String> onChanged;
  final bool onDark;

  @override
  State<StreamGroupSearch> createState() => _StreamGroupSearchState();
}

class _StreamGroupSearchState extends State<StreamGroupSearch> {
  late final _controller = TextEditingController(text: widget.query);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = widget.onDark ? const Color(0x99FFFFFF) : context.palette.secondaryText;
    final text = widget.onDark ? const Color(0xFFFFFFFF) : context.palette.onSurface;
    return Row(
      children: [
        Icon(CupertinoIcons.search, size: 16, color: muted),
        const SizedBox(width: 6),
        Expanded(
          child: CupertinoTextField(
            controller: _controller,
            placeholder: context.l10n.mediaSearchTheseStreams,
            placeholderStyle: IosType.subheadline.copyWith(color: muted),
            style: IosType.subheadline.copyWith(color: text),
            decoration: null,
            padding: const EdgeInsets.symmetric(vertical: 10),
            autocorrect: false,
            textCapitalization: TextCapitalization.none,
            onChanged: (value) {
              widget.onChanged(value);
              setState(() {});
            },
          ),
        ),
        if (_controller.text.isNotEmpty)
          Semantics(
            button: true,
            label: context.l10n.mediaClearSearch,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _controller.clear();
                widget.onChanged('');
                setState(() {});
              },
              child: Icon(CupertinoIcons.xmark_circle_fill, size: 16, color: muted),
            ),
          ),
      ],
    );
  }
}

/// Which groups are expanded and what each one's search says, keyed by group name.
class StreamGroupState {
  StreamGroupState({Set<String>? expanded, Map<String, String>? queries})
    : expanded = expanded ?? {},
      queries = queries ?? {};

  final Set<String> expanded;
  final Map<String, String> queries;

  bool isExpanded(String group) => expanded.contains(group);

  void toggle(String group) {
    if (!expanded.remove(group)) expanded.add(group);
  }

  String query(String group) => queries[group] ?? '';
}
