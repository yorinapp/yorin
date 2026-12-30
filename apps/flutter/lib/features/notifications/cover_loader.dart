/// Loads a cover to a temporary file for a notification attachment (iOS `UpdateNotifier.coverAttachment`): five
/// seconds at most, null when it fails.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef CoverLoader = Future<String?> Function(String url, {String? referer});

class DioCoverLoader {
  DioCoverLoader({Dio? dio, Future<Directory> Function()? tempDir, this.timeout = const Duration(seconds: 5)})
      : _dio = dio ?? Dio(),
        _tempDir = tempDir ?? getTemporaryDirectory;

  final Dio _dio;
  final Future<Directory> Function() _tempDir;
  final Duration timeout;

  Future<String?> call(String url, {String? referer}) async {
    try {
      return await _load(url, referer).timeout(timeout);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _load(String url, String? referer) async {
    final response = await _dio.get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes, headers: {'Referer': ?referer}),
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) return null;
    final dir = await _tempDir();
    final extension = _extension(url);
    final file = File(p.join(dir.path, 'notification-cover-${DateTime.now().microsecondsSinceEpoch}$extension'));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static String _extension(String url) {
    final ext = p.extension(Uri.tryParse(url)?.path ?? '').toLowerCase();
    return const {'.jpg', '.jpeg', '.png', '.gif', '.webp'}.contains(ext) ? ext : '.jpg';
  }
}

final coverLoaderProvider = Provider<CoverLoader>((ref) => DioCoverLoader().call);
