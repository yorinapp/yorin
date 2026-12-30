/// A pure-Dart SMB2 client: dialects 2.0.2 and 2.1 over TCP 445, NTLMv2 inside SPNEGO, optional message signing, tree
/// connect, directory listing and ranged reads. No native code, so it runs on every platform. SMB1 and SMB3-only
/// servers are not supported (Samba, Windows, NAS boxes and routers all still speak 2.x).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../l10n/l10n.dart';
import 'lan_crypto.dart';

/// An SMB failure: [status] is the NT status the server answered (0 for a local problem).
class SmbException implements Exception {
  const SmbException(this.message, {this.status = 0});
  final String message;
  final int status;

  bool get isAuth => status == SmbStatus.logonFailure || status == SmbStatus.accessDenied ||
      status == SmbStatus.accountDisabled || status == SmbStatus.accountRestriction || status == SmbStatus.passwordExpired ||
      status == SmbStatus.accountLockedOut;

  bool get isNotFound => status == SmbStatus.objectNameNotFound || status == SmbStatus.objectPathNotFound ||
      status == SmbStatus.badNetworkName || status == SmbStatus.noSuchFile;

  @override
  String toString() => message;
}

abstract final class SmbStatus {
  static const success = 0x00000000;
  static const pending = 0x00000103;
  static const noMoreFiles = 0x80000006;
  static const moreProcessingRequired = 0xC0000016;
  static const accessDenied = 0xC0000022;
  static const noSuchFile = 0xC000000F;
  static const endOfFile = 0xC0000011;
  static const objectNameNotFound = 0xC0000034;
  static const objectPathNotFound = 0xC000003A;
  static const logonFailure = 0xC000006D;
  static const accountRestriction = 0xC000006E;
  static const passwordExpired = 0xC0000071;
  static const accountDisabled = 0xC0000072;
  static const accountLockedOut = 0xC0000234;
  static const badNetworkName = 0xC00000CC;
}

/// One entry of a directory.
class SmbDirEntry {
  const SmbDirEntry({required this.name, required this.folder, required this.size, required this.hidden});
  final String name;
  final bool folder;
  final int size;
  final bool hidden;
}

/// An open file: its handle and size.
class SmbFileHandle {
  const SmbFileHandle._(this._id, this.size);
  final Uint8List _id;
  final int size;
}

/// NTLMv2 (MS-NLMP) for the session setup. Pure functions over the messages.
abstract final class Ntlm {
  static final _signature = ascii.encode('NTLMSSP\x00');
  static const _flags = 0x00000001 | 0x00000004 | 0x00000010 | 0x00000200 | 0x00008000 | 0x00080000 | 0x00800000 | 0x20000000 | 0x80000000;

  static Uint8List utf16le(String text) {
    final out = Uint8List(text.length * 2);
    for (var i = 0; i < text.length; i++) {
      out[i * 2] = text.codeUnitAt(i) & 0xFF;
      out[i * 2 + 1] = text.codeUnitAt(i) >> 8;
    }
    return out;
  }

  static Uint8List hmacMd5(List<int> key, List<int> data) => Uint8List.fromList(Hmac(md5, key).convert(data).bytes);

  /// The negotiate message (type 1).
  static Uint8List negotiate() {
    final out = ByteData(32);
    final bytes = out.buffer.asUint8List()..setRange(0, 8, _signature);
    out.setUint32(8, 1, Endian.little);
    out.setUint32(12, _flags, Endian.little);
    return bytes;
  }

  /// The challenge message's parts.
  static ({int flags, Uint8List challenge, Uint8List targetInfo})? parseChallenge(Uint8List message) {
    if (message.length < 48) return null;
    for (var i = 0; i < 8; i++) {
      if (message[i] != _signature[i]) return null;
    }
    final view = ByteData.sublistView(message);
    if (view.getUint32(8, Endian.little) != 2) return null;
    final flags = view.getUint32(20, Endian.little);
    final infoLength = view.getUint16(40, Endian.little);
    final infoOffset = view.getUint32(44, Endian.little);
    if (infoOffset + infoLength > message.length) return null;
    return (
      flags: flags,
      challenge: Uint8List.sublistView(message, 24, 32),
      targetInfo: Uint8List.sublistView(message, infoOffset, infoOffset + infoLength),
    );
  }

  /// The `MsvAvTimestamp` (8 bytes) of a target-info list, when the server sent one.
  static Uint8List? timestampOf(Uint8List info) {
    final view = ByteData.sublistView(info);
    var at = 0;
    while (at + 4 <= info.length) {
      final id = view.getUint16(at, Endian.little);
      final length = view.getUint16(at + 2, Endian.little);
      if (id == 0) return null;
      if (id == 7 && length == 8 && at + 4 + 8 <= info.length) return Uint8List.sublistView(info, at + 4, at + 12);
      at += 4 + length;
    }
    return null;
  }

  static Uint8List filetimeNow() {
    final ticks = (DateTime.now().toUtc().millisecondsSinceEpoch + 11644473600000) * 10000;
    return (ByteData(8)..setUint64(0, ticks, Endian.little)).buffer.asUint8List();
  }

  /// The authenticate message (type 3) and the session base key (the signing key when no key exchange is used).
  static ({Uint8List message, Uint8List sessionKey}) authenticate({
    required Uint8List challengeMessage,
    required String user,
    required String domain,
    required String password,
    Uint8List? clientChallenge,
    Uint8List? time,
    String workstation = 'YORIN',
  }) {
    final parsed = parseChallenge(challengeMessage);
    if (parsed == null) throw SmbException(currentL10n().serversSmbBadSignIn);
    final random = Random.secure();
    final cc = clientChallenge ?? Uint8List.fromList(List.generate(8, (_) => random.nextInt(256)));
    final serverTime = timestampOf(parsed.targetInfo);
    final stamp = time ?? serverTime ?? filetimeNow();
    final ntowf = hmacMd5(md4(utf16le(password)), utf16le(user.toUpperCase() + domain));
    final temp = BytesBuilder()
      ..add([1, 1, 0, 0, 0, 0, 0, 0])
      ..add(stamp)
      ..add(cc)
      ..add([0, 0, 0, 0])
      ..add(parsed.targetInfo)
      ..add([0, 0, 0, 0]);
    final tempBytes = temp.toBytes();
    final proof = hmacMd5(ntowf, [...parsed.challenge, ...tempBytes]);
    final ntResponse = Uint8List.fromList([...proof, ...tempBytes]);
    final sessionKey = hmacMd5(ntowf, proof);
    final lmResponse = serverTime != null
        ? Uint8List(24)
        : Uint8List.fromList([...hmacMd5(ntowf, [...parsed.challenge, ...cc]), ...cc]);
    final domainBytes = utf16le(domain), userBytes = utf16le(user), hostBytes = utf16le(workstation);
    final flags = parsed.flags & (_flags | 0x00020000 | 0x00000008);
    const header = 64;
    final fields = <Uint8List>[lmResponse, ntResponse, domainBytes, userBytes, hostBytes, Uint8List(0)];
    final builder = BytesBuilder();
    final head = ByteData(header);
    head.buffer.asUint8List().setRange(0, 8, _signature);
    head.setUint32(8, 3, Endian.little);
    var offset = header;
    for (var i = 0; i < fields.length; i++) {
      final at = 12 + i * 8;
      head.setUint16(at, fields[i].length, Endian.little);
      head.setUint16(at + 2, fields[i].length, Endian.little);
      head.setUint32(at + 4, offset, Endian.little);
      offset += fields[i].length;
    }
    head.setUint32(60, flags, Endian.little);
    builder.add(head.buffer.asUint8List());
    for (final field in fields) {
      builder.add(field);
    }
    return (message: builder.toBytes(), sessionKey: sessionKey);
  }
}

/// The little SPNEGO wrapping Windows wants around NTLMSSP.
abstract final class Spnego {
  static Uint8List _len(int n) {
    if (n < 0x80) return Uint8List.fromList([n]);
    if (n < 0x100) return Uint8List.fromList([0x81, n]);
    return Uint8List.fromList([0x82, n >> 8, n & 0xFF]);
  }

  static Uint8List _tlv(int tag, List<int> body) => Uint8List.fromList([tag, ..._len(body.length), ...body]);

  static const _spnegoOid = [0x06, 0x06, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x02];
  static const _ntlmOid = [0x06, 0x0a, 0x2b, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x02, 0x0a];

  /// `NegTokenInit` offering NTLMSSP with [ntlm] as the first token.
  static Uint8List init(List<int> ntlm) {
    final mechTypes = _tlv(0xa0, _tlv(0x30, _ntlmOid));
    final mechToken = _tlv(0xa2, _tlv(0x04, ntlm));
    final body = _tlv(0xa0, _tlv(0x30, [...mechTypes, ...mechToken]));
    return _tlv(0x60, [..._spnegoOid, ...body]);
  }

  /// `NegTokenResp` carrying [ntlm].
  static Uint8List response(List<int> ntlm) => _tlv(0xa1, _tlv(0x30, _tlv(0xa2, _tlv(0x04, ntlm))));

  /// The NTLMSSP message inside a server token (or the token itself when it isn't wrapped).
  static Uint8List? unwrap(Uint8List token) {
    final marker = ascii.encode('NTLMSSP\x00');
    outer:
    for (var i = 0; i + marker.length <= token.length; i++) {
      for (var j = 0; j < marker.length; j++) {
        if (token[i + j] != marker[j]) continue outer;
      }
      return Uint8List.sublistView(token, i);
    }
    return null;
  }
}

class _Frame {
  _Frame(this.status, this.flags, this.treeId, this.sessionId, this.body, this.messageId);
  final int status;
  final int flags;
  final int treeId;
  final int sessionId;
  final Uint8List body;
  final int messageId;
}

/// A connection to one SMB2 server, signed in; call [treeConnect] for a share.
class Smb2Connection {
  Smb2Connection._(this._socket, this.host);

  final Socket _socket;
  final String host;
  final _buffer = BytesBuilder(copy: false);
  var _have = 0;
  Completer<void>? _wake;
  Object? _failure;
  var _messageId = 0;
  var _sessionId = 0;
  int _treeId = 0;
  var _dialect = 0;
  var _maxRead = 65536;
  var _maxTransact = 65536;
  Uint8List? _signingKey;
  Future<void> _turn = Future.value();
  var _closed = false;

  static const _commandNegotiate = 0, _commandSession = 1, _commandTree = 3, _commandCreate = 5, _commandClose = 6;
  static const _commandRead = 8, _commandQueryDirectory = 0x0E, _commandLogoff = 2;

  bool get isOpen => !_closed;

  /// Connects, negotiates and signs in. An empty [user] signs in as `guest`.
  static Future<Smb2Connection> connect({
    required String host,
    int port = 445,
    required String user,
    required String password,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final Socket socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
    } on Object catch (error) {
      throw SmbException(currentL10n().serversCantReach(host, '${error is SocketException ? error.message : error}'));
    }
    socket.setOption(SocketOption.tcpNoDelay, true);
    final connection = Smb2Connection._(socket, host);
    connection._listen();
    try {
      await connection._negotiate().timeout(timeout);
      await connection._signIn(user, password).timeout(timeout);
    } on TimeoutException {
      await connection.close();
      throw SmbException(currentL10n().serversDidntAnswer(host));
    } on Object {
      await connection.close();
      rethrow;
    }
    return connection;
  }

  void _listen() {
    _socket.listen(
      (data) {
        _buffer.add(data);
        _have += data.length;
        _notify();
      },
      onError: (Object error) {
        _failure = error;
        _closed = true;
        _notify();
      },
      onDone: () {
        _failure ??= SmbException(currentL10n().serversConnectionClosed);
        _closed = true;
        _notify();
      },
      cancelOnError: true,
    );
  }

  void _notify() {
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  Uint8List _pending = Uint8List(0);

  Future<Uint8List> _readExactly(int count) async {
    while (_have + _pending.length < count) {
      if (_closed) throw _failure is SmbException ? _failure! : SmbException(currentL10n().serversConnectionClosed);
      _wake = Completer<void>();
      if (_have + _pending.length >= count) break;
      await _wake!.future;
    }
    if (_have > 0) {
      final more = _buffer.takeBytes();
      _have = 0;
      _pending = _pending.isEmpty ? more : Uint8List.fromList([..._pending, ...more]);
    }
    final out = Uint8List.sublistView(_pending, 0, count);
    _pending = Uint8List.sublistView(_pending, count);
    return Uint8List.fromList(out);
  }

  Future<_Frame> _readFrame() async {
    final head = await _readExactly(4);
    final length = (head[1] << 16) | (head[2] << 8) | head[3];
    if (length < 64) throw SmbException(currentL10n().serversShortMessage);
    final message = await _readExactly(length);
    if (message[0] != 0xFE) throw SmbException(currentL10n().serversSmb1);
    final view = ByteData.sublistView(message);
    return _Frame(
      view.getUint32(8, Endian.little),
      view.getUint32(16, Endian.little),
      view.getUint32(36, Endian.little),
      view.getUint64(40, Endian.little),
      Uint8List.sublistView(message, 64),
      view.getUint64(24, Endian.little),
    );
  }

  /// One request and its answer; requests are queued so concurrent callers (the loopback bridge) take turns.
  Future<_Frame> _send(int command, Uint8List body, {int tree = 0, List<int> okStatuses = const []}) {
    final result = Completer<_Frame>();
    final previous = _turn;
    _turn = result.future.then<void>((_) {}, onError: (Object _) {});
    previous.then((_) async {
      try {
        result.complete(await _exchange(command, body, tree, okStatuses));
      } on Object catch (error) {
        result.completeError(error);
      }
    });
    return result.future;
  }

  Future<_Frame> _exchange(int command, Uint8List body, int tree, List<int> okStatuses) async {
    if (_closed) throw _failure is SmbException ? _failure! : SmbException(currentL10n().serversConnectionClosed);
    final id = _messageId++;
    final message = Uint8List(64 + body.length);
    final view = ByteData.sublistView(message);
    message.setRange(0, 4, [0xFE, 0x53, 0x4D, 0x42]);
    view.setUint16(4, 64, Endian.little);
    view.setUint16(12, command, Endian.little);
    view.setUint16(14, 16, Endian.little);
    view.setUint64(24, id, Endian.little);
    view.setUint32(36, tree, Endian.little);
    view.setUint64(40, _sessionId, Endian.little);
    message.setRange(64, message.length, body);
    final key = _signingKey;
    if (key != null && command != _commandNegotiate) {
      view.setUint32(16, 0x8, Endian.little);
      final mac = Hmac(sha256, key).convert(message).bytes;
      message.setRange(48, 64, mac);
    }
    final frame = Uint8List(4 + message.length)
      ..[1] = (message.length >> 16) & 0xFF
      ..[2] = (message.length >> 8) & 0xFF
      ..[3] = message.length & 0xFF
      ..setRange(4, 4 + message.length, message);
    _socket.add(frame);
    try {
      await _socket.flush();
    } on Object catch (error) {
      _closed = true;
      throw SmbException(currentL10n().serversConnectionDropped('$error'));
    }
    while (true) {
      final reply = await _readFrame();
      if (reply.status == SmbStatus.pending && (reply.flags & 0x2) != 0) continue;
      if (reply.messageId != id) continue;
      if (reply.status != SmbStatus.success && !okStatuses.contains(reply.status)) {
        throw SmbException(_describe(reply.status), status: reply.status);
      }
      return reply;
    }
  }

  static String _describe(int status) => switch (status) {
        SmbStatus.logonFailure || SmbStatus.accountRestriction || SmbStatus.passwordExpired || SmbStatus.accountLockedOut =>
          currentL10n().serversWrongPassword,
        SmbStatus.accountDisabled => currentL10n().serversAccountDisabled,
        SmbStatus.accessDenied => currentL10n().serversAccessDenied,
        SmbStatus.badNetworkName => currentL10n().serversNoShare,
        SmbStatus.objectNameNotFound || SmbStatus.objectPathNotFound || SmbStatus.noSuchFile => currentL10n().serversFolderGone,
        _ => currentL10n().serversAnsweredCode('0x${status.toRadixString(16).toUpperCase().padLeft(8, '0')}'),
      };

  Future<void> _negotiate() async {
    final body = ByteData(36 + 4);
    body.setUint16(0, 36, Endian.little);
    body.setUint16(2, 2, Endian.little);
    body.setUint16(4, 1, Endian.little); // signing enabled
    final random = Random.secure();
    final bytes = body.buffer.asUint8List();
    for (var i = 12; i < 28; i++) {
      bytes[i] = random.nextInt(256);
    }
    body.setUint16(36, 0x0202, Endian.little);
    body.setUint16(38, 0x0210, Endian.little);
    final reply = await _send(_commandNegotiate, bytes);
    if (reply.body.length < 64) throw SmbException(currentL10n().serversBadHandshake);
    final view = ByteData.sublistView(reply.body);
    _serverSigningRequired = (view.getUint16(2, Endian.little) & 0x2) != 0;
    _dialect = view.getUint16(4, Endian.little);
    if (_dialect != 0x0202 && _dialect != 0x0210) {
      throw SmbException(currentL10n().serversDialect('0x${_dialect.toRadixString(16)}'));
    }
    _maxTransact = view.getUint32(28, Endian.little);
    _maxRead = view.getUint32(32, Endian.little);
    if (_maxRead < 4096) _maxRead = 65536;
  }

  var _serverSigningRequired = false;

  Future<void> _signIn(String user, String password) async {
    var account = user.trim();
    var domain = '';
    final slash = account.indexOf('\\');
    if (slash >= 0) {
      domain = account.substring(0, slash);
      account = account.substring(slash + 1);
    }
    final guest = account.isEmpty;
    if (guest) account = 'Guest';
    final first = await _send(
      _commandSession,
      _sessionBody(Spnego.init(Ntlm.negotiate())),
      okStatuses: const [SmbStatus.moreProcessingRequired],
    );
    _sessionId = first.sessionId;
    final challenge = Spnego.unwrap(_securityBuffer(first.body));
    if (challenge == null) throw SmbException(currentL10n().serversSmbBadSignIn);
    final auth = Ntlm.authenticate(challengeMessage: challenge, user: account, domain: domain, password: guest ? '' : password);
    final last = await _send(_commandSession, _sessionBody(Spnego.response(auth.message)));
    final flags = ByteData.sublistView(last.body).getUint16(2, Endian.little);
    final isGuest = (flags & 0x1) != 0 || (flags & 0x2) != 0;
    if (_serverSigningRequired && !isGuest) _signingKey = auth.sessionKey;
  }

  Uint8List _sessionBody(Uint8List token) {
    final body = Uint8List(24 + token.length);
    final view = ByteData.sublistView(body);
    view.setUint16(0, 25, Endian.little);
    body[3] = _serverSigningRequired ? 2 : 1;
    view.setUint16(12, 88, Endian.little);
    view.setUint16(14, token.length, Endian.little);
    body.setRange(24, body.length, token);
    return body;
  }

  Uint8List _securityBuffer(Uint8List body) {
    final view = ByteData.sublistView(body);
    final offset = view.getUint16(4, Endian.little) - 64;
    final length = view.getUint16(6, Endian.little);
    if (offset < 0 || offset + length > body.length) return Uint8List(0);
    return Uint8List.sublistView(body, offset, offset + length);
  }

  /// Opens a share (`docs`, not `\\host\docs`).
  Future<void> treeConnect(String share) async {
    final path = Ntlm.utf16le('\\\\$host\\$share');
    final body = Uint8List(8 + path.length);
    final view = ByteData.sublistView(body);
    view.setUint16(0, 9, Endian.little);
    view.setUint16(4, 72, Endian.little);
    view.setUint16(6, path.length, Endian.little);
    body.setRange(8, body.length, path);
    final reply = await _send(_commandTree, body);
    _treeId = reply.treeId;
  }

  Future<({Uint8List id, int size, bool folder})> _create(String path, {required bool folder}) async {
    final name = Ntlm.utf16le(path.replaceAll('/', '\\'));
    final body = Uint8List(56 + max(1, name.length));
    final view = ByteData.sublistView(body);
    view.setUint16(0, 57, Endian.little);
    view.setUint32(4, 2, Endian.little); // impersonation
    view.setUint32(24, 0x00100081, Endian.little); // list/read data, read attributes, synchronize
    view.setUint32(32, 7, Endian.little); // share read, write, delete
    view.setUint32(36, 1, Endian.little); // open existing
    view.setUint32(40, folder ? 0x1 : 0x40, Endian.little);
    view.setUint16(44, 120, Endian.little);
    view.setUint16(46, name.length, Endian.little);
    body.setRange(56, 56 + name.length, name);
    final reply = await _send(_commandCreate, body, tree: _treeId);
    final out = ByteData.sublistView(reply.body);
    final attributes = out.getUint32(56, Endian.little);
    return (
      id: Uint8List.fromList(reply.body.sublist(64, 80)),
      size: out.getUint64(48, Endian.little),
      folder: (attributes & 0x10) != 0,
    );
  }

  Future<void> _closeHandle(Uint8List id) async {
    final body = Uint8List(24);
    ByteData.sublistView(body).setUint16(0, 24, Endian.little);
    body.setRange(8, 24, id);
    try {
      await _send(_commandClose, body, tree: _treeId);
    } on SmbException {
      // The handle is gone with the connection; nothing to do.
    }
  }

  /// The entries of a folder (`Movies/Action`; empty for the share's root), without `.` and `..`.
  Future<List<SmbDirEntry>> list(String path) async {
    final dir = await _create(path, folder: true);
    final out = <SmbDirEntry>[];
    try {
      final pattern = Ntlm.utf16le('*');
      var first = true;
      while (true) {
        final body = Uint8List(32 + pattern.length);
        final view = ByteData.sublistView(body);
        view.setUint16(0, 33, Endian.little);
        body[2] = 0x03; // FileBothDirectoryInformation
        body[3] = first ? 0x1 : 0;
        body.setRange(8, 24, dir.id);
        view.setUint16(24, 96, Endian.little);
        view.setUint16(26, pattern.length, Endian.little);
        view.setUint32(28, min(_maxTransact, 65536), Endian.little);
        body.setRange(32, body.length, pattern);
        first = false;
        final _Frame reply;
        try {
          reply = await _send(_commandQueryDirectory, body, tree: _treeId);
        } on SmbException catch (error) {
          if (error.status == SmbStatus.noMoreFiles) break;
          rethrow;
        }
        out.addAll(parseDirectory(reply.body));
      }
    } finally {
      await _closeHandle(dir.id);
    }
    return out;
  }

  /// A `QUERY_DIRECTORY` response body's entries (`FileBothDirectoryInformation`).
  static List<SmbDirEntry> parseDirectory(Uint8List responseBody) {
    final view = ByteData.sublistView(responseBody);
    final offset = view.getUint16(2, Endian.little) - 64;
    final length = view.getUint32(4, Endian.little);
    if (offset < 0 || offset + length > responseBody.length) return const [];
    final out = <SmbDirEntry>[];
    var at = offset;
    while (true) {
      if (at + 94 > responseBody.length) break;
      final next = view.getUint32(at, Endian.little);
      final size = view.getUint64(at + 40, Endian.little);
      final attributes = view.getUint32(at + 56, Endian.little);
      final nameLength = view.getUint32(at + 60, Endian.little);
      if (at + 94 + nameLength > responseBody.length) break;
      final units = <int>[];
      for (var i = 0; i < nameLength; i += 2) {
        units.add(view.getUint16(at + 94 + i, Endian.little));
      }
      final name = String.fromCharCodes(units);
      if (name != '.' && name != '..') {
        out.add(SmbDirEntry(name: name, folder: (attributes & 0x10) != 0, size: size, hidden: (attributes & 0x2) != 0));
      }
      if (next == 0) break;
      at += next;
    }
    return out;
  }

  /// Opens a file for reading.
  Future<SmbFileHandle> open(String path) async {
    final file = await _create(path, folder: false);
    return SmbFileHandle._(file.id, file.size);
  }

  Future<void> closeFile(SmbFileHandle handle) => _closeHandle(handle._id);

  /// Up to [length] bytes at [offset]; fewer at the end of the file, empty past it.
  Future<Uint8List> read(SmbFileHandle handle, int offset, int length) async {
    final wanted = min(length, min(_maxRead, 65536));
    final body = Uint8List(49);
    final view = ByteData.sublistView(body);
    view.setUint16(0, 49, Endian.little);
    body[2] = 0x50;
    view.setUint32(4, wanted, Endian.little);
    view.setUint64(8, offset, Endian.little);
    body.setRange(16, 32, handle._id);
    final _Frame reply;
    try {
      reply = await _send(_commandRead, body, tree: _treeId);
    } on SmbException catch (error) {
      if (error.status == SmbStatus.endOfFile) return Uint8List(0);
      rethrow;
    }
    final out = ByteData.sublistView(reply.body);
    final dataOffset = reply.body[2] - 64;
    final dataLength = out.getUint32(4, Endian.little);
    if (dataOffset < 0 || dataOffset + dataLength > reply.body.length) throw SmbException(currentL10n().serversBadRead);
    return Uint8List.sublistView(reply.body, dataOffset, dataOffset + dataLength);
  }

  Future<void> close() async {
    if (_closed && _failure != null) {
      _socket.destroy();
      return;
    }
    try {
      if (_sessionId != 0 && !_closed) {
        final body = Uint8List(4);
        ByteData.sublistView(body).setUint16(0, 4, Endian.little);
        await _send(_commandLogoff, body).timeout(const Duration(seconds: 2));
      }
    } on Object {
      // Closing anyway.
    }
    _closed = true;
    _socket.destroy();
  }
}
