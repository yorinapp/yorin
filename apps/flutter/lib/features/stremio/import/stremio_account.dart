/// The linked Stremio account: the session key (secure store, this device only, never in backups or sync), the
/// account's email and when the last import happened (small settings), and the change time the last import reached
/// (port of `StremioAccount.swift`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/stremio_storage.dart';

class StremioAccountState {
  const StremioAccountState({this.isConnected = false, this.email, this.lastImportAt, this.lastMtime, this.loaded = false});
  final bool isConnected;
  final String? email;
  final DateTime? lastImportAt;

  /// Milliseconds of the newest Stremio change the last import read; null before the first import.
  final int? lastMtime;
  final bool loaded;
}

final stremioAccountProvider = NotifierProvider<StremioAccountNotifier, StremioAccountState>(StremioAccountNotifier.new);

class StremioAccountNotifier extends Notifier<StremioAccountState> {
  @override
  StremioAccountState build() {
    _load();
    return const StremioAccountState();
  }

  Future<void> _load() async {
    final prefs = await ref.read(stremioPreferencesProvider.future);
    final key = await ref.read(stremioSecretStoreProvider).read(StremioKeys.authKey);
    if (!ref.mounted) return;
    final stamp = prefs.getInt(StremioKeys.lastImportAt) ?? 0;
    state = StremioAccountState(
      isConnected: key != null,
      email: prefs.getString(StremioKeys.email),
      lastImportAt: stamp > 0 ? DateTime.fromMillisecondsSinceEpoch(stamp) : null,
      lastMtime: prefs.getInt(StremioKeys.lastMtime),
      loaded: true,
    );
  }

  Future<String?> authKey() => ref.read(stremioSecretStoreProvider).read(StremioKeys.authKey);

  Future<void> connect({required String authKey, required String email}) async {
    await ref.read(stremioSecretStoreProvider).write(StremioKeys.authKey, authKey);
    final prefs = await ref.read(stremioPreferencesProvider.future);
    await prefs.setString(StremioKeys.email, email);
    state = StremioAccountState(
      isConnected: true,
      email: email,
      lastImportAt: state.lastImportAt,
      lastMtime: state.lastMtime,
      loaded: true,
    );
  }

  Future<void> imported({int? mtime, DateTime? at}) async {
    final prefs = await ref.read(stremioPreferencesProvider.future);
    final when = at ?? DateTime.now();
    if (mtime != null) await prefs.setInt(StremioKeys.lastMtime, mtime);
    await prefs.setInt(StremioKeys.lastImportAt, when.millisecondsSinceEpoch);
    state = StremioAccountState(
      isConnected: state.isConnected,
      email: state.email,
      lastImportAt: when,
      lastMtime: mtime ?? state.lastMtime,
      loaded: true,
    );
  }

  /// Forgets the session and what the last import reached, so another account starts from scratch.
  Future<void> forget() async {
    await ref.read(stremioSecretStoreProvider).write(StremioKeys.authKey, null);
    final prefs = await ref.read(stremioPreferencesProvider.future);
    for (final key in [StremioKeys.email, StremioKeys.lastMtime, StremioKeys.lastImportAt]) {
      await prefs.remove(key);
    }
    state = const StremioAccountState(loaded: true);
  }
}
