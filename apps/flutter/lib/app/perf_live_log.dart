/// A frame recorder for builds made with `--dart-define=YORIN_PERF_LOG=true` (profile builds on a device): once a
/// second one line with the screen on top, the frames drawn, how many missed 120 Hz (8.3 ms) and 60 Hz (16.7 ms), and
/// the worst build and raster times; every frame over 16.7 ms gets a line of its own. Lines go to the console and to
/// Documents/perf-live.txt. Without the define [perfLiveLogEnabled] is a false constant and none of this is compiled in.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show FlutterTimeline, TimedBlock;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

const perfLiveLogEnabled = bool.fromEnvironment('YORIN_PERF_LOG');

/// With `--dart-define=YORIN_PERF_PROFILE=true` as well: every widget's build time is recorded, and each
/// frame whose build took over 40 ms is followed by the widgets (and framework phases) that took its time.
const perfLiveProfile = bool.fromEnvironment('YORIN_PERF_PROFILE');

abstract final class PerfLiveLog {
  static IOSink? _file;
  static final _frames = <ui.FrameTiming>[];
  static final _clock = Stopwatch();

  /// Starts recording; call once after the binding exists.
  static Future<void> start() async {
    if (!perfLiveLogEnabled) return;
    _clock.start();
    try {
      final docs = await getApplicationDocumentsDirectory();
      _file = File('${docs.path}/perf-live.txt').openWrite(mode: FileMode.append);
    } catch (error) {
      debugPrint('perf-live: no log file ($error)');
    }
    _line('--- start ${DateTime.now()}${perfLiveProfile ? ' (profiling builds)' : ''}');
    if (perfLiveProfile) {
      debugProfileBuildsEnabled = true;
      FlutterTimeline.debugCollectionEnabled = true;
    }
    SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
    Timer.periodic(const Duration(seconds: 1), (_) => _flush());
    Timer.periodic(const Duration(seconds: 10), (_) {
      final cache = PaintingBinding.instance.imageCache;
      _line('memory: rss ${ProcessInfo.currentRss >> 20} MB, image cache ${cache.currentSizeBytes >> 20} MB in '
          '${cache.currentSize} images, ${cache.liveImageCount} live');
    });
  }

  static void _line(String text) {
    final line = 'perf-live ${(_clock.elapsedMilliseconds / 1000).toStringAsFixed(1)}s $text';
    debugPrint(line);
    _file?.writeln(line);
  }

  static double _ms(Duration d) => d.inMicroseconds / 1000;

  static void _flush() {
    if (_frames.isEmpty) return;
    final frames = [..._frames];
    _frames.clear();
    final blocks = perfLiveProfile ? FlutterTimeline.debugCollect().timedBlocks : const <TimedBlock>[];
    final screen = _screen();
    var over8 = 0;
    var over16 = 0;
    var worstBuild = 0.0;
    var worstRaster = 0.0;
    for (final f in frames) {
      final total = _ms(f.totalSpan);
      final build = _ms(f.buildDuration);
      final raster = _ms(f.rasterDuration);
      if (build > 8.3 || raster > 8.3) over8++;
      if (total > 16.7 && (build > 16.7 || raster > 16.7)) over16++;
      if (build > worstBuild) worstBuild = build;
      if (raster > worstRaster) worstRaster = raster;
      if (build > 16.7 || raster > 16.7) {
        _line('  SLOW frame build ${build.toStringAsFixed(1)} raster ${raster.toStringAsFixed(1)} '
            'total ${total.toStringAsFixed(1)} ms on $screen');
        if (perfLiveProfile && build > 40) _explain(f, blocks);
      }
    }
    _line('$screen: ${frames.length} frames, >8.3ms $over8, >16.7ms $over16, worst build '
        '${worstBuild.toStringAsFixed(1)} raster ${worstRaster.toStringAsFixed(1)} ms');
  }

  /// The blocks inside [frame]'s build with the most time of their own.
  static void _explain(ui.FrameTiming frame, List<TimedBlock> all) {
    final from = frame.timestampInMicroseconds(ui.FramePhase.buildStart).toDouble();
    final to = frame.timestampInMicroseconds(ui.FramePhase.buildFinish).toDouble();
    final blocks = [
      for (final b in all)
        if (b.start >= from - 500 && b.end <= to + 500) b,
    ]..sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : b.end.compareTo(a.end));
    final self = <String, double>{};
    final stack = <(TimedBlock, List<double>)>[];
    var covered = 0.0;
    void close(double until) {
      while (stack.isNotEmpty && stack.last.$1.end <= until) {
        final (block, children) = stack.removeLast();
        self[block.name] = (self[block.name] ?? 0) + block.duration - children.fold(0.0, (a, b) => a + b);
        if (stack.isNotEmpty) {
          stack.last.$2.add(block.duration);
        } else {
          covered += block.duration;
        }
      }
    }

    for (final block in blocks) {
      close(block.start);
      stack.add((block, <double>[]));
    }
    close(double.infinity);
    final top = self.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    _line('    outside timed blocks ${((to - from - covered) / 1000).toStringAsFixed(1)} ms; most: '
        '${top.take(10).map((e) => '${e.key} ${(e.value / 1000).toStringAsFixed(1)}').join(', ')}');
  }

  /// The top route of the innermost navigator on screen: its name, title, or page widget.
  static String _screen() {
    final names = <String>[];
    void visit(Element element) {
      if (element is StatefulElement && element.state is NavigatorState) {
        if (!TickerMode.valuesOf(element).enabled) return;
        Route<dynamic>? top;
        (element.state as NavigatorState).popUntil((route) {
          top = route;
          return true;
        });
        if (top case final route?) names.add(_name(route));
      }
      element.visitChildElements(visit);
    }

    try {
      WidgetsBinding.instance.rootElement?.visitChildElements(visit);
    } catch (_) {}
    return names.isEmpty ? '?' : names.join(' > ');
  }

  static String _name(Route<dynamic> route) {
    final settings = route.settings;
    if (settings is Page<dynamic>) {
      final child = switch (settings) {
        final dynamic page when _hasChild(page) => (page.child as Widget).runtimeType.toString(),
        _ => null,
      };
      return [settings.name, child].whereType<String>().join(' ');
    }
    if (route is PageRoute<dynamic>) {
      final title = (route as dynamic).title;
      if (title is String && title.isNotEmpty) return title;
    }
    return settings.name ?? route.runtimeType.toString();
  }

  static bool _hasChild(dynamic page) {
    try {
      return page.child is Widget;
    } catch (_) {
      return false;
    }
  }
}
