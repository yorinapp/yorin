import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/importer/shared_prefs_xml.dart';

void main() {
  test('parses every value kind Android writes', () {
    final values = parseSharedPrefsXml('''<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="text">a &amp; b &lt;c&gt; &quot;d&quot; &apos;e&apos; &#10;&#x41;</string>
    <string name="empty"></string>
    <boolean name="on" value="true" />
    <boolean name="off" value="false"/>
    <int name="count" value="-3" />
    <long name="big" value="8425771932667600381" />
    <float name="ratio" value="1.5" />
    <set name="langs">
        <string>en</string>
        <string>ja &amp; ko</string>
    </set>
    <set name="none" />
    <null name="gone" />
</map>
''');
    expect(values['text'], 'a & b <c> "d" \'e\' \nA');
    expect(values['empty'], '');
    expect(values['on'], true);
    expect(values['off'], false);
    expect(values['count'], -3);
    expect(values['big'], 8425771932667600381);
    expect(values['ratio'], 1.5);
    expect(values['langs'], {'en', 'ja & ko'});
    expect(values['none'], <String>{});
    expect(values.containsKey('gone'), isFalse);
  });

  test('an empty map and a non-preferences file', () {
    expect(parseSharedPrefsXml('<?xml version="1.0"?><map />'), isEmpty);
    expect(parseSharedPrefsXml('<map></map>'), isEmpty);
    expect(() => parseSharedPrefsXml('<html></html>'), throwsFormatException);
  });

  test('SharedPrefsFile reads typed values and tolerates a missing file', () {
    final dir = Directory.systemTemp.createTempSync('prefs-');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/p.xml').writeAsStringSync(
      '<map><set name="s"><string>b</string><string>a</string></set><int name="i" value="2" /></map>',
    );
    final file = SharedPrefsFile.read(dir.path, 'p');
    expect(file.stringSet('s'), ['a', 'b']);
    expect(file.integer('i'), 2);
    expect(file.decimal('i'), 2.0);
    expect(file.string('i'), isNull);
    expect(SharedPrefsFile.read(dir.path, 'missing').isEmpty, isTrue);
  });
}
