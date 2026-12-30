// The shared fixtures in `contracts/fixtures` at the monorepo root, the same files the iOS, Android and desktop
// tests read (`apps/ios/Packages/MangaKit/Tests/MediaCoreTests/Fixtures.swift`).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:yorin/domain/media/media_http.dart';

/// `contracts/fixtures`, from `apps/flutter` (where `flutter test` runs).
final fixtureRoot = Directory('../../contracts/fixtures');

Uint8List fixtureBytes(String path) => File('${fixtureRoot.path}/$path').readAsBytesSync();

String fixtureText(String path) => File('${fixtureRoot.path}/$path').readAsStringSync();

Map<String, dynamic> fixtureJson(String path) => jsonDecode(fixtureText(path)) as Map<String, dynamic>;

/// Loose JSON accessors: null for missing and `null`.
int? jInt(Object? v) => v is num ? v.toInt() : null;
double? jDouble(Object? v) => v is num ? v.toDouble() : null;
String? jString(Object? v) => v is String ? v : null;
bool jBool(Object? v) => v == true;
Map<String, dynamic>? jObject(Object? v) => v is Map ? v.cast<String, dynamic>() : null;
List<dynamic> jArray(Object? v) => v is List ? v : const [];
List<Map<String, dynamic>> jObjects(Object? v) => jArray(v).map(jObject).whereType<Map<String, dynamic>>().toList();

/// Records requests and answers from a fixed table; unknown URLs throw.
class StubMediaHttp extends MediaHttp {
  StubMediaHttp(this.responses);

  final Map<String, MediaHttpResponse> responses;
  final List<String> requests = [];

  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) async {
    requests.add(url);
    final response = responses[url];
    if (response == null) throw const MediaHttpException('cannot find host');
    return response;
  }
}
