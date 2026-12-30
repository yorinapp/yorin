/// P2P from one episode to the next, and what happens when a torrent gets no peers (port of
/// `MediaCore/Stremio/P2PContinuity.swift`; docs/MEDIA_PLAN.md, "P2P: next episode, start deadline, retries").
library;

import 'stream_provider.dart';
import '../../l10n/l10n.dart';

/// What a stream that played was: the next episode looks for the same.
class StreamTrait {
  const StreamTrait({
    required this.provider,
    required this.isP2P,
    this.resolution,
    this.sizeBytes,
    this.releaseGroup,
  });

  /// `StreamProvider.name` of its label.
  final String provider;
  final bool isP2P;

  /// Height ("1080p" → 1080), when known.
  final int? resolution;
  final int? sizeBytes;

  /// Lower-cased (`StreamProvider.releaseGroup`).
  final String? releaseGroup;

  Map<String, Object?> toJson() => {
    'provider': provider,
    'isP2P': isP2P,
    'resolution': ?resolution,
    'sizeBytes': ?sizeBytes,
    'releaseGroup': ?releaseGroup,
  };

  static StreamTrait? fromJson(Object? json) {
    if (json is! Map) return null;
    final provider = json['provider'];
    if (provider is! String) return null;
    return StreamTrait(
      provider: provider,
      isP2P: json['isP2P'] == true,
      resolution: (json['resolution'] as num?)?.toInt(),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt(),
      releaseGroup: json['releaseGroup'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StreamTrait &&
      other.provider == provider &&
      other.isP2P == isP2P &&
      other.resolution == resolution &&
      other.sizeBytes == sizeBytes &&
      other.releaseGroup == releaseGroup;

  @override
  int get hashCode => Object.hash(provider, isP2P, resolution, sizeBytes, releaseGroup);
}

/// One stream the next episode could start with, as [SameSourceRule] sees it.
class SourceCandidate {
  const SourceCandidate({
    this.label,
    required this.isP2P,
    this.resolution,
    this.sizeBytes,
    this.releaseGroup,
    this.fits = true,
  });

  final String? label;
  final bool isP2P;
  final int? resolution;
  final int? sizeBytes;
  final String? releaseGroup;

  /// A P2P torrent fits in free space; always true for web streams and unknown sizes.
  final bool fits;
}

/// Rule 1: the next episode keeps the source and kind.
abstract final class SameSourceRule {
  /// [items] with the previous provider's streams of the same kind first (same resolution, then the same release
  /// group, then the nearest size), then that provider's other kind, then everything else in the order given. A P2P
  /// torrent that can't fit is never moved forward.
  static List<Item> order<Item>(
    List<Item> items, {
    required StreamTrait previous,
    required SourceCandidate Function(Item) describe,
  }) {
    final sameKind = <({int index, List<int> key, Item item})>[];
    final otherKind = <Item>[];
    final rest = <Item>[];
    for (var index = 0; index < items.length; index++) {
      final item = items[index];
      final candidate = describe(item);
      if (!(candidate.fits || !candidate.isP2P) || !StreamProvider.matches(candidate.label, previous.provider)) {
        rest.add(item);
        continue;
      }
      if (candidate.isP2P == previous.isP2P) {
        sameKind.add((index: index, key: closeness(candidate, previous), item: item));
      } else {
        otherKind.add(item);
      }
    }
    sameKind.sort((a, b) {
      final byKey = _compareKeys(a.key, b.key);
      return byKey != 0 ? byKey : a.index.compareTo(b.index);
    });
    return [for (final s in sameKind) s.item, ...otherKind, ...rest];
  }

  static int _compareKeys(List<int> a, List<int> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return a.length.compareTo(b.length);
  }

  /// Lower is closer: resolution steps away, a different release group, size difference in tenths.
  static List<int> closeness(SourceCandidate candidate, StreamTrait previous) {
    final had = previous.resolution;
    final has = candidate.resolution;
    final steps = had != null && has != null
        ? (step(had) - step(has)).abs()
        : (had == null && has == null ? 0 : 1);
    final group = previous.releaseGroup == null ? 0 : (candidate.releaseGroup == previous.releaseGroup ? 0 : 1);
    final hadSize = previous.sizeBytes;
    final hasSize = candidate.sizeBytes;
    final int size;
    if (hadSize != null && hadSize > 0 && hasSize != null && hasSize > 0) {
      final tenths = ((hasSize - hadSize).abs() / hadSize * 10).round();
      size = tenths > 100 ? 100 : tenths;
    } else {
      size = hadSize == null ? 0 : 100;
    }
    return [steps, group, size];
  }

  /// 2160 → 0, 1440 → 1, 1080 → 2, 720 → 3, 576/480 → 4, lower → 5.
  static int step(int height) {
    if (height >= 2000) return 0;
    if (height >= 1300) return 1;
    if (height >= 1000) return 2;
    if (height >= 700) return 3;
    if (height >= 470) return 4;
    return 5;
  }
}

/// Rule 2: how long a stream may take to start.
abstract final class P2PStartRule {
  /// Torrent info and peers (the engine gives up resolving after 60 s).
  static const torrentStartSeconds = 100.0;

  /// A P2P start always gets the torrent deadline, whatever started it; a web stream its own.
  static double deadline({required bool isP2P, required double webSeconds}) =>
      isP2P ? (webSeconds > torrentStartSeconds ? webSeconds : torrentStartSeconds) : webSeconds;
}

/// Why a P2P torrent failed, for [P2PRetryRule].
enum P2PFailure {
  /// No torrent info or no peers by the deadline ("No peers found for this torrent", the player's timeout).
  noPeers,

  /// The video doesn't fit in free space.
  noSpace,

  /// Torrents can't start at all here: streaming off, needs a VPN, the explanation not accepted.
  blocked,

  /// Anything else (no video file, stalled, ended early).
  other;

  /// From the engine's or the player's message.
  static P2PFailure classify(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('no peers') || lower.contains('took too long') || lower.contains('timed out')) {
      return P2PFailure.noPeers;
    }
    if (lower.contains('free space')) return P2PFailure.noSpace;
    if (lower.contains('vpn') ||
        lower.contains('streaming is off') ||
        lower.contains('needs your ok') ||
        lower.contains('accept how torrent')) {
      return P2PFailure.blocked;
    }
    return P2PFailure.other;
  }
}

/// A P2P torrent the failed one could be replaced with (the same episode's list, in its order).
class P2PCandidate {
  const P2PCandidate({required this.key, this.label, this.fits = true, this.tried = false});

  /// The listed offer's URL (`yorin-torrent://…`).
  final String key;
  final String? label;
  final bool fits;
  final bool tried;
}

/// What one episode's P2P attempts were.
class P2PAttempts {
  /// Torrents started (offer keys), first start only, per provider.
  final Map<String, List<String>> started = {};

  /// Torrents already started again (one per episode).
  final Set<String> retried = {};

  void didStart(String key, {required String provider}) {
    final list = started.putIfAbsent(provider, () => []);
    if (!list.contains(key)) list.add(key);
  }
}

sealed class P2PRetryStep {
  const P2PRetryStep();
}

/// Start the same torrent again from scratch.
final class P2PRetry extends P2PRetryStep {
  const P2PRetry(this.key);
  final String key;

  @override
  bool operator ==(Object other) => other is P2PRetry && other.key == key;
  @override
  int get hashCode => Object.hash('retry', key);
  @override
  String toString() => 'retry($key)';
}

/// Start this torrent of the same add-on.
final class P2PNext extends P2PRetryStep {
  const P2PNext(this.key);
  final String key;

  @override
  bool operator ==(Object other) => other is P2PNext && other.key == key;
  @override
  int get hashCode => Object.hash('next', key);
  @override
  String toString() => 'next($key)';
}

/// The add-on is done: failover goes on to other sources (no other P2P on its own).
final class P2PFallBack extends P2PRetryStep {
  const P2PFallBack();

  @override
  bool operator ==(Object other) => other is P2PFallBack;
  @override
  int get hashCode => 'fallBack'.hashCode;
  @override
  String toString() => 'fallBack';
}

/// Rule 3: retry, then the next torrent of the same add-on, then other sources.
abstract final class P2PRetryRule {
  /// Torrents from one add-on per episode (retries don't count).
  static const torrentsPerAddon = 3;

  static P2PRetryStep step({
    required String failedKey,
    required String provider,
    required P2PFailure failure,
    required P2PAttempts attempts,
    required List<P2PCandidate> candidates,
  }) {
    if (failure == P2PFailure.blocked) return const P2PFallBack();
    // One retry per episode: the torrent it started with (later ones go straight to the next).
    if (failure == P2PFailure.noPeers && attempts.retried.isEmpty) return P2PRetry(failedKey);
    final started = attempts.started[provider] ?? const <String>[];
    if ({...started, failedKey}.length >= torrentsPerAddon) return const P2PFallBack();
    for (final candidate in candidates) {
      if (candidate.key != failedKey &&
          !candidate.tried &&
          candidate.fits &&
          !started.contains(candidate.key) &&
          StreamProvider.matches(candidate.label, provider)) {
        return P2PNext(candidate.key);
      }
    }
    return const P2PFallBack();
  }

  /// The notice while it happens: "No peers yet · retrying…", "Trying the next Seeder stream…".
  static String? notice(P2PRetryStep step, {required String provider}) => switch (step) {
    P2PRetry() => currentL10n().coreP2pRetrying,
    P2PNext() => currentL10n().coreP2pNext(provider),
    P2PFallBack() => null,
  };
}
