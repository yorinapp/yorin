/// Android's `DelayedTrackingUpdateWorker.setupTask`: a one-off job that runs when a network is connected and backs
/// off exponentially from five minutes, through the same Dart dispatcher as the other background work. Only on
/// Android; elsewhere the queue is sent at launch, on resume and with the periodic jobs.
library;

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

const trackRetryTask = 'app.yorin.trackRetry';

Future<void> scheduleTrackRetry() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await Workmanager().registerOneOffTask(
      trackRetryTask,
      trackRetryTask,
      constraints: Constraints(networkType: NetworkType.connected),
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 5),
      existingWorkPolicy: ExistingWorkPolicy.replace,
    );
  } catch (error) {
    debugPrint('tracker retry not scheduled: $error');
  }
}
