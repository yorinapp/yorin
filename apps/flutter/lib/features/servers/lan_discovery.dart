/// LAN discovery of Yorin servers (`_yorin._tcp`, Bonjour/mDNS), port of `YorinServerDiscovery.swift`.
///
/// Two implementations behind [YorinServerDiscovery]:
/// - [MdnsYorinDiscovery]: a small pure-Dart mDNS browser (RFC 6762 queries over `dart:io` UDP), used on Android and
///   desktop. It needs no package; on Android the manifest needs `CHANGE_WIFI_MULTICAST_STATE`.
/// - [ChannelYorinDiscovery]: iOS and macOS, where raw multicast needs a restricted entitlement, so the native
///   `NWBrowser` is used through the `app.yorin/bonjour` channel (see the report's wiring for its Swift).
/// [platformYorinDiscovery] picks one; the app overrides [yorinDiscoveryProvider] with it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'yorin_server_hub.dart';

/// The service type Yorin servers advertise.
const yorinServiceType = '_yorin._tcp.local';

/// One resource record of a DNS message.
class DnsRecord {
  const DnsRecord({required this.name, required this.type, required this.ttl, this.target, this.port, this.address, this.text});
  final String name;
  final int type;
  final int ttl;

  /// PTR: the instance name; SRV: the host name.
  final String? target;
  final int? port;

  /// A: the IPv4 address as text.
  final String? address;

  /// TXT strings.
  final List<String>? text;
}

abstract final class Dns {
  static const typeA = 1, typePtr = 12, typeTxt = 16, typeSrv = 33;

  static void _name(BytesBuilder out, String name) {
    for (final label in name.split('.')) {
      if (label.isEmpty) continue;
      final bytes = utf8.encode(label);
      out
        ..addByte(bytes.length)
        ..add(bytes);
    }
    out.addByte(0);
  }

  /// A query for [name] of [type] (the unicast-response bit is set so answers come back to our port).
  static Uint8List query(String name, int type) {
    final out = BytesBuilder()
      ..add([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    _name(out, name);
    out.add([type >> 8, type & 0xFF, 0x80, 0x01]);
    return out.toBytes();
  }

  /// The records in a message's answer, authority and additional sections. Malformed messages give what parsed.
  static List<DnsRecord> parse(Uint8List data) {
    final records = <DnsRecord>[];
    try {
      final view = ByteData.sublistView(data);
      if (data.length < 12) return records;
      final questions = view.getUint16(4);
      final count = view.getUint16(6) + view.getUint16(8) + view.getUint16(10);
      var at = 12;
      for (var i = 0; i < questions; i++) {
        at = _skipName(data, at) + 4;
      }
      for (var i = 0; i < count; i++) {
        final (name, afterName) = readName(data, at);
        at = afterName;
        final type = view.getUint16(at);
        final ttl = view.getUint32(at + 4);
        final length = view.getUint16(at + 8);
        final start = at + 10;
        if (start + length > data.length) break;
        switch (type) {
          case typePtr:
            records.add(DnsRecord(name: name, type: type, ttl: ttl, target: readName(data, start).$1));
          case typeSrv:
            records.add(DnsRecord(name: name, type: type, ttl: ttl, port: view.getUint16(start + 4), target: readName(data, start + 6).$1));
          case typeA:
            if (length == 4) {
              records.add(DnsRecord(name: name, type: type, ttl: ttl, address: data.sublist(start, start + 4).join('.')));
            }
          case typeTxt:
            final strings = <String>[];
            var p = start;
            while (p < start + length) {
              final n = data[p];
              strings.add(utf8.decode(data.sublist(p + 1, p + 1 + n), allowMalformed: true));
              p += 1 + n;
            }
            records.add(DnsRecord(name: name, type: type, ttl: ttl, text: strings));
        }
        at = start + length;
      }
    } on Object {
      return records;
    }
    return records;
  }

  static int _skipName(Uint8List data, int from) {
    var at = from;
    while (true) {
      final length = data[at];
      if (length == 0) return at + 1;
      if (length & 0xC0 == 0xC0) return at + 2;
      at += 1 + length;
    }
  }

  /// A possibly compressed name at [from] and the offset after it.
  static (String, int) readName(Uint8List data, int from) {
    final labels = <String>[];
    var at = from;
    int? end;
    for (var hops = 0; hops < 32; hops++) {
      final length = data[at];
      if (length == 0) {
        end ??= at + 1;
        return (labels.join('.'), end);
      }
      if (length & 0xC0 == 0xC0) {
        end ??= at + 2;
        at = ((length & 0x3F) << 8) | data[at + 1];
        continue;
      }
      labels.add(utf8.decode(data.sublist(at + 1, at + 1 + length), allowMalformed: true));
      at += 1 + length;
    }
    throw const FormatException('DNS name loops');
  }
}

/// What the browser has learned: instances, their SRV records and the hosts' addresses.
class MdnsBook {
  final instances = <String>{};
  final _srv = <String, ({String host, int port})>{};
  final _addresses = <String, String>{};

  /// Applies a message; true when the list of instances changed.
  bool apply(List<DnsRecord> records, {String service = yorinServiceType}) {
    var changed = false;
    for (final r in records) {
      switch (r.type) {
        case Dns.typePtr when r.name.toLowerCase() == service:
          final instance = r.target!;
          if (r.ttl == 0) {
            changed |= instances.remove(instance);
          } else {
            changed |= instances.add(instance);
          }
        case Dns.typeSrv:
          _srv[r.name] = (host: r.target!, port: r.port!);
        case Dns.typeA:
          _addresses[r.name.toLowerCase()] = r.address!;
      }
    }
    return changed;
  }

  /// `http://ip:port` for an instance, when its SRV and A records are known.
  String? addressOf(String instance) {
    final srv = _srv[instance];
    if (srv == null) return null;
    final ip = _addresses[srv.host.toLowerCase()];
    return ip == null ? null : 'http://$ip:${srv.port}';
  }

  /// The instance's label: `My NAS._yorin._tcp.local` is "My NAS".
  static String label(String instance) {
    final suffix = '.$yorinServiceType';
    return instance.toLowerCase().endsWith(suffix) ? instance.substring(0, instance.length - suffix.length) : instance;
  }
}

/// The pure-Dart browser.
class MdnsYorinDiscovery implements YorinServerDiscovery {
  MdnsYorinDiscovery({this.service = yorinServiceType});

  final String service;
  final _book = MdnsBook();
  static final _group = InternetAddress('224.0.0.251');

  Future<RawDatagramSocket> _open() async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0, reuseAddress: true);
    socket.multicastHops = 255;
    try {
      for (final interface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        try {
          socket.joinMulticast(_group, interface);
        } on Object {
          // An interface without multicast.
        }
      }
    } on Object {
      // Unicast answers still arrive.
    }
    return socket;
  }

  void _ask(RawDatagramSocket socket, String name, int type) {
    try {
      socket.send(Dns.query(name, type), _group, 5353);
    } on Object {
      // No route right now; the next round tries again.
    }
  }

  @override
  Stream<List<FoundYorinServer>> search() {
    late StreamController<List<FoundYorinServer>> controller;
    StreamSubscription<RawSocketEvent>? subscription;
    Timer? timer;
    RawDatagramSocket? socket;

    List<FoundYorinServer> snapshot() => [
          for (final instance in _book.instances) FoundYorinServer(name: MdnsBook.label(instance), id: instance),
        ];

    Future<void> start() async {
      try {
        final s = socket = await _open();
        subscription = s.listen((event) {
          if (event != RawSocketEvent.read) return;
          Datagram? datagram;
          while ((datagram = s.receive()) != null) {
            if (_book.apply(Dns.parse(datagram!.data), service: service) && !controller.isClosed) controller.add(snapshot());
          }
        });
        var round = 0;
        void ask() {
          _ask(s, service, Dns.typePtr);
          for (final instance in _book.instances) {
            if (_book.addressOf(instance) == null) _ask(s, instance, Dns.typeSrv);
          }
          round++;
        }

        ask();
        timer = Timer.periodic(const Duration(seconds: 2), (_) {
          if (round >= 8) return;
          ask();
        });
        if (_book.instances.isNotEmpty) controller.add(snapshot());
      } on Object catch (error) {
        if (!controller.isClosed) {
          controller.addError(error);
          await controller.close();
        }
      }
    }

    controller = StreamController<List<FoundYorinServer>>(
      onListen: start,
      onCancel: () async {
        timer?.cancel();
        await subscription?.cancel();
        socket?.close();
      },
    );
    return controller.stream;
  }

  @override
  Future<String?> address(FoundYorinServer server) async {
    final known = _book.addressOf(server.id);
    if (known != null) return known;
    final socket = await _open();
    final completer = Completer<String?>();
    final subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? datagram;
      while ((datagram = socket.receive()) != null) {
        _book.apply(Dns.parse(datagram!.data), service: service);
      }
      final found = _book.addressOf(server.id);
      if (found != null && !completer.isCompleted) completer.complete(found);
    });
    try {
      for (var i = 0; i < 3 && !completer.isCompleted; i++) {
        _ask(socket, server.id, Dns.typeSrv);
        final srv = _book._srv[server.id];
        if (srv != null) _ask(socket, srv.host, Dns.typeA);
        await Future.any([completer.future, Future<void>.delayed(const Duration(milliseconds: 1500))]);
      }
      return completer.isCompleted ? await completer.future : _book.addressOf(server.id);
    } finally {
      await subscription.cancel();
      socket.close();
    }
  }
}

/// Native Bonjour through `app.yorin/bonjour`: `browse` and `stopBrowse` (results arrive as `found` calls with the
/// list of service names) and `resolve` (a service name to `http://ip:port`, or null).
class ChannelYorinDiscovery implements YorinServerDiscovery {
  ChannelYorinDiscovery({MethodChannel? channel}) : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'app.yorin/bonjour';
  final MethodChannel _channel;

  @override
  Stream<List<FoundYorinServer>> search() {
    late StreamController<List<FoundYorinServer>> controller;
    controller = StreamController<List<FoundYorinServer>>(
      onListen: () async {
        _channel.setMethodCallHandler((call) async {
          if (call.method != 'found') return;
          final names = (call.arguments as List?)?.cast<String>() ?? const <String>[];
          if (!controller.isClosed) controller.add([for (final n in names) FoundYorinServer(name: n, id: n)]);
        });
        try {
          await _channel.invokeMethod<void>('browse', {'type': '_yorin._tcp'});
        } on PlatformException catch (error) {
          controller.addError(error);
          await controller.close();
        } on MissingPluginException catch (error) {
          controller.addError(error);
          await controller.close();
        }
      },
      onCancel: () async {
        _channel.setMethodCallHandler(null);
        try {
          await _channel.invokeMethod<void>('stopBrowse');
        } on Object {
          // Nothing was browsing.
        }
      },
    );
    return controller.stream;
  }

  @override
  Future<String?> address(FoundYorinServer server) async {
    try {
      return await _channel.invokeMethod<String>('resolve', {'name': server.id, 'type': '_yorin._tcp'});
    } on Object {
      return null;
    }
  }
}

/// The browser for this platform: native Bonjour on Apple platforms, pure-Dart mDNS elsewhere, nothing on the web.
YorinServerDiscovery platformYorinDiscovery() {
  try {
    if (Platform.isIOS || Platform.isMacOS) return ChannelYorinDiscovery();
    return MdnsYorinDiscovery();
  } on Object {
    return const NoYorinDiscovery();
  }
}
