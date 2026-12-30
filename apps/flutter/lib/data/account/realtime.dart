/// A small Supabase Realtime client for the account's now-playing channel (iOS `YorinAccount/RealtimeProtocol.swift`
/// and `RealtimeClient.swift`): the Phoenix protocol (vsn 1.0.0, one JSON object per frame), a 25 s heartbeat, the
/// refreshed access token pushed to the channel, and a reconnect with backoff. Tokens are only ever put into frames,
/// never into logs or errors. No Flutter imports.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'account_api.dart';
import 'cloud_json.dart';
import 'continue_on.dart';

/// What a Supabase Realtime socket says to us, after [RealtimeProtocol.decode].
sealed class RealtimeEvent {
  const RealtimeEvent();
}

/// `phx_reply` to the join: the channel is open (`ok`) or refused.
class RealtimeJoined extends RealtimeEvent {
  const RealtimeJoined(this.ok);
  final bool ok;
  @override
  bool operator ==(Object other) => other is RealtimeJoined && other.ok == ok;
  @override
  int get hashCode => ok.hashCode;
}

/// A `set` broadcast: a device wrote its now-playing row.
class RealtimeNowPlayingSet extends RealtimeEvent {
  const RealtimeNowPlayingSet(this.row);
  final NowPlayingRow row;
}

/// A `clear` broadcast: a device's row was deleted.
class RealtimeNowPlayingClear extends RealtimeEvent {
  const RealtimeNowPlayingClear(this.deviceId);
  final String deviceId;
  @override
  bool operator ==(Object other) => other is RealtimeNowPlayingClear && other.deviceId == deviceId;
  @override
  int get hashCode => deviceId.hashCode;
}

/// `phx_error` or `phx_close` on the channel.
class RealtimeChannelClosed extends RealtimeEvent {
  const RealtimeChannelClosed();
  @override
  bool operator ==(Object other) => other is RealtimeChannelClosed;
  @override
  int get hashCode => 1;
}

/// The socket dropped or could not connect; the client is retrying with backoff.
class RealtimeDisconnected extends RealtimeEvent {
  const RealtimeDisconnected();
  @override
  bool operator ==(Object other) => other is RealtimeDisconnected;
  @override
  int get hashCode => 2;
}

/// Replies to heartbeats and access-token pushes, system messages, anything else.
class RealtimeOther extends RealtimeEvent {
  const RealtimeOther();
  @override
  bool operator ==(Object other) => other is RealtimeOther;
  @override
  int get hashCode => 3;
}

/// The Phoenix channel protocol as pure encode and decode functions.
abstract final class RealtimeProtocol {
  static const heartbeatInterval = Duration(seconds: 25);

  /// `<supabase url>/realtime/v1/websocket?apikey=<key>&vsn=1.0.0` over wss.
  static Uri socketUrl(Uri base, String key) {
    final path = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
    return base.replace(
      scheme: base.scheme == 'http' ? 'ws' : 'wss',
      path: '$path/realtime/v1/websocket',
      queryParameters: {'apikey': key, 'vsn': '1.0.0'},
    );
  }

  /// The channel topic for the user's now-playing rows.
  static String nowPlayingTopic(String userId) => 'realtime:now_playing:${userId.toLowerCase()}';

  static String join(String topic, String accessToken, int ref) => encode(topic, 'phx_join', ref, ref, {
    'config': {
      'broadcast': {'self': false},
      'presence': {'enabled': false},
      'private': true,
    },
    'access_token': accessToken,
  });

  static String heartbeat(int ref) => encode('phoenix', 'heartbeat', ref, null, {});

  /// Sent when the access token was refreshed, so the channel keeps authorising.
  static String accessToken(String topic, String token, int ref, int? joinRef) =>
      encode(topic, 'access_token', ref, joinRef, {'access_token': token});

  static String leave(String topic, int ref, int? joinRef) => encode(topic, 'phx_leave', ref, joinRef, {});

  static String encode(String topic, String event, int ref, int? joinRef, JsonMap payload) => Cj.encode({
    'topic': topic,
    'event': event,
    'payload': payload,
    'ref': '$ref',
    if (joinRef != null) 'join_ref': '$joinRef',
  });

  /// One incoming frame for [topic]. Frames for other topics, malformed frames and unknown broadcasts are
  /// [RealtimeOther].
  static RealtimeEvent decode(String data, String topic) {
    Object? parsed;
    try {
      parsed = jsonDecode(data);
    } on FormatException {
      return const RealtimeOther();
    }
    final frame = Cj.object(parsed);
    final event = frame == null ? null : Cj.string(frame['event']);
    if (frame == null || Cj.string(frame['topic']) != topic || event == null) return const RealtimeOther();
    final payload = Cj.object(frame['payload']) ?? const {};
    switch (event) {
      case 'phx_reply':
        // Heartbeat and token replies come on other refs; a join reply carries the channel's `response`.
        if (Cj.object(payload['response']) == null && Cj.string(payload['status']) != 'error') {
          return const RealtimeOther();
        }
        return RealtimeJoined(Cj.string(payload['status']) == 'ok');
      case 'phx_error':
      case 'phx_close':
        return const RealtimeChannelClosed();
      case 'broadcast':
        final inner = Cj.object(payload['payload']) ?? const {};
        switch (Cj.string(payload['event'])) {
          case 'set':
            final id = Cj.string(inner['device_id']);
            final rowData = Cj.object(inner['data']);
            if (id == null || rowData == null) return const RealtimeOther();
            final at = Cj.integer(inner['at']) ?? Cj.integer(rowData['at']) ?? 0;
            return RealtimeNowPlayingSet(NowPlayingRow(deviceId: id, data: rowData, at: at));
          case 'clear':
            final id = Cj.string(inner['device_id']);
            if (id == null) return const RealtimeOther();
            return RealtimeNowPlayingClear(id.toLowerCase());
          default:
            return const RealtimeOther();
        }
      default:
        return const RealtimeOther();
    }
  }

  /// Seconds to wait before reconnect number [attempt] (0 = first retry): 1, 2, 4 … capped at 30, plus up to a
  /// quarter as jitter ([jitter] 0 … 1).
  static double backoff(int attempt, {double jitter = 0}) {
    final base = math.min(30.0, (1 << math.min(math.max(attempt, 0), 5)).toDouble());
    return base * (1 + 0.25 * math.min(math.max(jitter, 0), 1));
  }
}

/// Opens a WebSocket; tests replace it.
typedef RealtimeConnector = Future<WebSocket> Function(Uri url);

/// One connection at a time; events come out of [events]; [RealtimeDisconnected] and [RealtimeChannelClosed] tell
/// the caller to poll meanwhile.
class RealtimeClient {
  RealtimeClient(this._api, {RealtimeConnector? connect, math.Random? random})
    : _connect = connect ?? ((url) => WebSocket.connect(url.toString())),
      _random = random ?? math.Random();

  final AccountApi _api;
  final RealtimeConnector _connect;
  final math.Random _random;
  final _events = StreamController<RealtimeEvent>.broadcast();
  bool _running = false;
  int _ref = 0;
  int? _joinRef;
  String _sentToken = '';
  WebSocket? _socket;
  Timer? _heartbeat;
  Completer<void>? _sleep;

  Stream<RealtimeEvent> get events => _events.stream;

  /// Connects and keeps reconnecting until [stop].
  void start() {
    if (_running) return;
    _running = true;
    unawaited(_run());
  }

  Future<void> stop() async {
    _running = false;
    _heartbeat?.cancel();
    _heartbeat = null;
    final sleep = _sleep;
    if (sleep != null && !sleep.isCompleted) sleep.complete();
    await _socket?.close(WebSocketStatus.goingAway);
    _socket = null;
  }

  Future<void> dispose() async {
    await stop();
    await _events.close();
  }

  Future<void> _run() async {
    var attempt = 0;
    while (_running) {
      final joined = await _connectOnce();
      if (!_running) return;
      _emit(const RealtimeDisconnected());
      attempt = joined ? 0 : attempt + 1;
      final delay = RealtimeProtocol.backoff(math.max(0, attempt - 1), jitter: _random.nextDouble());
      final sleep = Completer<void>();
      _sleep = sleep;
      final timer = Timer(Duration(milliseconds: (delay * 1000).round()), () {
        if (!sleep.isCompleted) sleep.complete();
      });
      await sleep.future;
      timer.cancel();
    }
  }

  void _emit(RealtimeEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  int _nextRef() => ++_ref;

  /// One connection; true when the channel was joined before it ended.
  Future<bool> _connectOnce() async {
    final session = _api.session;
    if (session == null) return false;
    final String token;
    try {
      token = await _api.accessToken();
    } catch (_) {
      return false;
    }
    final topic = RealtimeProtocol.nowPlayingTopic(session.userId);
    final WebSocket socket;
    try {
      socket = await _connect(RealtimeProtocol.socketUrl(_api.config.baseUrl, _api.config.key));
    } catch (_) {
      return false;
    }
    if (!_running) {
      await socket.close(WebSocketStatus.goingAway);
      return false;
    }
    _socket = socket;
    final join = _nextRef();
    _joinRef = join;
    _sentToken = token;
    socket.add(RealtimeProtocol.join(topic, token, join));
    _heartbeat = Timer.periodic(RealtimeProtocol.heartbeatInterval, (_) => unawaited(_beat(socket, topic)));
    var joined = false;
    try {
      await for (final message in socket) {
        if (!_running) break;
        final text = message is String ? message : utf8.decode(message as List<int>, allowMalformed: true);
        final event = RealtimeProtocol.decode(text, topic);
        if (event is RealtimeJoined) {
          if (!event.ok) {
            _emit(event);
            return false;
          }
          joined = true;
        }
        _emit(event);
        if (event is RealtimeChannelClosed) break;
      }
    } catch (_) {
      // The socket dropped; the loop reconnects.
    } finally {
      _heartbeat?.cancel();
      _heartbeat = null;
      _socket = null;
      await socket.close(WebSocketStatus.goingAway);
    }
    return joined;
  }

  Future<void> _beat(WebSocket socket, String topic) async {
    if (socket.readyState != WebSocket.open) return;
    socket.add(RealtimeProtocol.heartbeat(_nextRef()));
    // `accessToken()` refreshes the session when it nears its end; the channel gets the new token.
    try {
      final token = await _api.accessToken();
      if (token != _sentToken && socket.readyState == WebSocket.open) {
        _sentToken = token;
        socket.add(RealtimeProtocol.accessToken(topic, token, _nextRef(), _joinRef));
      }
    } catch (_) {}
  }
}
