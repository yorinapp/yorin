/// The Featured carousel on Discover (port of `DiscoverHero`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/widgets/ios_type.dart';
import '../catalog/catalog_models.dart';
import '../media_widgets.dart';
import 'catalog_actions.dart';
import '../../../l10n/l10n.dart';

class DiscoverHero extends StatefulWidget {
  const DiscoverHero({super.key, required this.items});
  final List<CatalogMedia> items;

  @override
  State<DiscoverHero> createState() => _DiscoverHeroState();
}

class _DiscoverHeroState extends State<DiscoverHero> {
  late final PageController _controller = PageController(viewportFraction: 0.92);
  Timer? _timer;
  int _index = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (_dragging || widget.items.length < 2 || !_controller.hasClients) return;
      _controller.animateToPage((_index + 1) % widget.items.length,
          duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final cardHeight = (width * 0.92 - 10) / 1.6;
    return Semantics(
      label: context.l10n.mediaFeatured,
      child: Column(
        children: [
          SizedBox(
            height: cardHeight,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollStartNotification && n.dragDetails != null) _dragging = true;
                if (n is ScrollEndNotification) _dragging = false;
                return false;
              },
              child: PageView.builder(
                controller: _controller,
                itemCount: widget.items.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: _HeroCard(media: widget.items[i]),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.items.length; i++)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: CupertinoColors.label.resolveFrom(context).withValues(alpha: i == _index ? 0.75 : 0.2),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.media});
  final CatalogMedia media;

  @override
  Widget build(BuildContext context) {
    final actions = CatalogActions.of(context);
    final label = [...media.genres.take(2), ?media.startYear?.toString()].join(' · ');
    return GestureDetector(
      onTap: () => actions.info(media),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaImage(url: media.banner, seed: media.title),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.25, 0.6, 1],
                  colors: [Color(0x00000000), Color(0x73000000), Color(0xD9000000)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label.isNotEmpty)
                    Text(label, style: IosType.footnote.copyWith(fontWeight: FontWeight.w500, color: const Color(0xCCFFFFFF))),
                  const SizedBox(height: 6),
                  Text(media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.title2.copyWith(fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF))),
                  const SizedBox(height: 10),
                  Row(children: [
                    GestureDetector(
                      onTap: () => actions.open(media),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: const ShapeDecoration(shape: StadiumBorder(), color: Color(0xFFFFFFFF)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(CupertinoIcons.play_fill, size: 14, color: Color(0xFF000000)),
                          const SizedBox(width: 6),
                          Text(context.l10n.mediaWatch,
                              style: IosType.subheadline.copyWith(fontWeight: FontWeight.w600, color: const Color(0xFF000000))),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _RoundButton(icon: CupertinoIcons.plus, label: context.l10n.mediaPlanToWatch, onTap: () => actions.addToPlan(media)),
                    const SizedBox(width: 10),
                    _RoundButton(icon: CupertinoIcons.info, label: context.l10n.mediaInfo, onTap: () => actions.info(media)),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0x80000000),
              border: Border.all(color: const Color(0x59FFFFFF)),
            ),
            child: Icon(icon, size: 17, color: const Color(0xFFFFFFFF)),
          ),
        ),
      );
}

class DiscoverHeroSkeleton extends StatelessWidget {
  const DiscoverHeroSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: AspectRatio(aspectRatio: 1.6, child: SkeletonShape(radius: 18)),
      );
}
