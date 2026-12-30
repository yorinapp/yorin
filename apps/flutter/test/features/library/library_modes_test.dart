import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/library/library_modes.dart';

void main() {
  const defaults = ModeFlags(media: true, novels: false);

  test('modes on by default: manga, anime, movies and TV', () {
    expect(defaults.onModes, [LibraryMode.manga, LibraryMode.anime, LibraryMode.moviesTV]);
  });

  test('the last mode on cannot be turned off', () {
    const only = ModeFlags(media: false, novels: false);
    expect(only.onModes, [LibraryMode.manga]);
    expect(only.canTurnOff(LibraryMode.manga), isFalse);
    expect(only.setting(LibraryMode.manga, on: false), isNull);
  });

  test('turning one media mode off keeps the feature while the other is on', () {
    final next = defaults.setting(LibraryMode.anime, on: false)!;
    expect(next.media, isTrue);
    expect(next.isOn(LibraryMode.moviesTV), isTrue);
    expect(next.isOn(LibraryMode.anime), isFalse);
  });

  test('turning both media modes off switches the feature off', () {
    final next = defaults.setting(LibraryMode.anime, on: false)!.setting(LibraryMode.moviesTV, on: false)!;
    expect(next.media, isFalse);
  });

  test('turning the feature on for one leaves the other off', () {
    const off = ModeFlags(media: false, novels: false);
    final next = off.setting(LibraryMode.anime, on: true)!;
    expect(next.isOn(LibraryMode.anime), isTrue);
    expect(next.isOn(LibraryMode.moviesTV), isFalse);
  });

  test('books follow their own switch', () {
    final next = defaults.setting(LibraryMode.novels, on: true)!;
    expect(next.onModes, contains(LibraryMode.novels));
  });

  test('normalized resolves leftovers', () {
    const odd = ModeFlags(media: true, novels: true, hidden: {LibraryMode.novels, LibraryMode.anime, LibraryMode.moviesTV});
    final fixed = odd.normalized;
    expect(fixed.novels, isFalse);
    expect(fixed.media, isFalse);
    expect(fixed.onModes, [LibraryMode.manga]);
  });

  test('the effective mode falls back to the first one that is on', () {
    final state = ModeState(flags: const ModeFlags(media: true, novels: false, hidden: {LibraryMode.manga}), stored: LibraryMode.manga);
    expect(state.mode, LibraryMode.anime);
    expect(const ModeState(stored: LibraryMode.moviesTV).mode, LibraryMode.moviesTV);
    expect(const ModeState(flags: ModeFlags(media: false, novels: false), stored: LibraryMode.anime).mode, LibraryMode.manga);
  });
}
