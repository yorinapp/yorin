import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';
import 'package:yorin/features/stremio/data/stremio_storage.dart';

void main() {
  test('a start that fails still ends the wait, so Browse does not spin forever', () async {
    final container = ProviderContainer(
      overrides: [stremioPreferencesProvider.overrideWith((ref) => Future.error(StateError('no preferences')))],
    );
    addTearDown(container.dispose);
    final sub = container.listen(stremioHubProvider, (_, _) {});
    addTearDown(sub.close);
    expect(container.read(stremioHubProvider).started, isFalse);
    await expectLater(container.read(stremioHubProvider.notifier).start(), throwsStateError);
    expect(container.read(stremioHubProvider).started, isTrue);
    expect(container.read(stremioHubProvider).addons, isEmpty);
  });
}
