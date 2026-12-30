import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/importer/legacy_tracking_queue.dart';
import 'package:yorin/data/importer/shared_prefs_xml.dart';

void main() {
  test('every queued update, by track id, with Float noise rounded away', () {
    final prefs = SharedPrefsFile(parseSharedPrefsXml('''
<map>
    <float name="42" value="12.100000381469727" />
    <float name="7" value="3.0" />
    <float name="1000000000000" value="250.5" />
</map>'''));
    expect(parseNativeTrackingQueue(prefs), const [
      NativeQueuedTrackUpdate(trackId: 7, lastChapterRead: 3),
      NativeQueuedTrackUpdate(trackId: 42, lastChapterRead: 12.1),
      NativeQueuedTrackUpdate(trackId: 1000000000000, lastChapterRead: 250.5),
    ]);
  });

  test('what native would not have written is skipped', () {
    final prefs = SharedPrefsFile(parseSharedPrefsXml('''
<map>
    <float name="abc" value="1.0" />
    <float name="5" value="-1.0" />
    <float name="6" value="NaN" />
    <string name="8">12</string>
    <int name="9" value="4" />
</map>'''));
    expect(parseNativeTrackingQueue(prefs), const [NativeQueuedTrackUpdate(trackId: 9, lastChapterRead: 4)]);
  });

  test('an absent or empty queue is empty', () {
    final dir = Directory.systemTemp.createTempSync('tracking_queue');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(readNativeTrackingQueue(dir.path), isEmpty);
    File(p.join(dir.path, 'tracking_queue.xml')).writeAsStringSync('<map />');
    expect(readNativeTrackingQueue(dir.path), isEmpty);
    File(p.join(dir.path, 'tracking_queue.xml')).writeAsStringSync('<map><float name="3" value="2.5" /></map>');
    expect(readNativeTrackingQueue(dir.path), const [NativeQueuedTrackUpdate(trackId: 3, lastChapterRead: 2.5)]);
  });
}
