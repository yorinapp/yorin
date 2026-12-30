import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/design/widgets/detent_sheet.dart';
import 'package:yorin/features/tracking/tracking_widgets.dart';

void main() {
  testWidgets('the tracker logo shows the initials when there is no bitmap', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TrackerLogo(tracker: TrackerId.hikka),
      ),
    );
    expect(find.text(TrackerId.hikka.logoInitials), findsOneWidget);
  });

  testWidgets('the tracker logo shows its bitmap, as iOS TrackerID.logoAsset', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TrackerLogo(tracker: TrackerId.aniList),
      ),
    );
    expect(find.text(TrackerId.aniList.logoInitials), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('the tracking sheet opens at the medium detent and drags to large, as MangaDetailsView', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    unawaited(showTrackerSheet<void>(context, (_) => ListView(children: const [Text('Tracking')]), detents: true));
    await tester.pumpAndSettle();
    expect(find.text('Tracking'), findsOneWidget);
    expect(find.byType(DetentSheet), findsOneWidget);
    final medium = tester.getTopLeft(find.text('Tracking')).dy;
    await tester.drag(find.text('Tracking'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Tracking')).dy, lessThan(medium));
  });
}
