import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/app_startup.dart';
import 'package:yorin/features/notifications/notification_providers.dart';

final _valueProvider = Provider<int>((ref) => 7);

void main() {
  testWidgets('every launch task runs once, even when the host is rebuilt and unmounted mid-launch', (tester) async {
    final ran = <String>[];
    final reads = <String, int>{};
    final accountGate = Completer<void>();
    final serversGate = Completer<void>();

    // Each task reads from the container after an await, as the real ones do after their first await.
    LaunchTask task(String name, {Completer<void>? gate, List<String> after = const []}) => LaunchTask(name, (c) async {
      if (gate != null) await gate.future;
      await Future<void>.delayed(Duration.zero);
      reads[name] = c.read(_valueProvider);
      ran.add(name);
    }, after: after);

    final tasks = [
      task('account', gate: accountGate),
      task('folder sync'),
      task('servers', gate: serversGate),
      task('android import'),
      task('onboarding', after: ['android import', 'servers']),
      task('backup'),
      LaunchTask('failing', (_) async => throw StateError('boom')),
      task('after failing', after: ['failing']),
    ];
    final container = ProviderContainer(
      overrides: [launchTasksProvider.overrideWithValue(tasks), notificationTapsProvider.overrideWith((ref) async {})],
    );
    addTearDown(container.dispose);

    Widget host(Key key) => UncontrolledProviderScope(
      container: container,
      child: AppStartupHost(key: key, child: const SizedBox()),
    );

    await tester.pumpWidget(host(const ValueKey(1)));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
    }

    await settle();
    // The account sync holds up nothing it doesn't need: everything but the servers' dependents is done.
    expect(ran, containsAll(['folder sync', 'android import', 'backup', 'after failing']));
    expect(ran, isNot(contains('account')));
    expect(ran, isNot(contains('onboarding')));

    // A new host (a remount) and then no host at all, while the account and servers are still running.
    await tester.pumpWidget(host(const ValueKey(2)));
    await tester.pump();
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const SizedBox()));

    accountGate.complete();
    serversGate.complete();
    await settle();

    expect(ran.toSet(), {
      'account',
      'folder sync',
      'servers',
      'android import',
      'onboarding',
      'backup',
      'after failing',
    });
    // Once each: the second host did not launch again.
    expect(ran.length, 7);
    expect(ran.indexOf('onboarding'), greaterThan(ran.indexOf('servers')));
    expect(reads.values.toSet(), {7});
  });

  test('the default launch keeps the import before onboarding and blocks nothing on the account', () {
    final byName = {for (final task in defaultLaunchTasks) task.name: task};
    expect(
      byName.keys,
      containsAll([
        'account',
        'folder sync',
        'book place',
        'media update',
        'servers',
        'social',
        'android import',
        'onboarding',
        'schedule',
        'backup',
        'download cleanup',
        'queue downloads',
        'torrent engine',
      ]),
    );
    expect(byName['onboarding']!.after, containsAll(['android import', 'servers']));
    expect(byName['queue downloads']!.after, ['download cleanup']);
    for (final task in defaultLaunchTasks) {
      expect(task.after, isNot(contains('account')), reason: task.name);
    }
  });
}
