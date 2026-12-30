import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/markup.dart';

void main() {
  test('xml: namespaces, attributes, cdata, comments and entities', () {
    final doc = parseMarkup('''<?xml version="1.0"?>
<!DOCTYPE feed [ <!ENTITY x "y"> ]>
<!-- c --><feed xmlns:dc="urn:x"><dc:title id='t1' a="1 &amp; 2">Hello &#233; &mdash; <![CDATA[<raw>]]></dc:title><empty/></feed>''');
    final feed = doc.root!;
    expect(feed.name, 'feed');
    final title = feed.firstChild('title')!;
    expect(title.name, 'dc:title');
    expect(title.attr('id'), 't1');
    expect(title.attr('a'), '1 & 2');
    expect(title.text, 'Hello é — <raw>');
    expect(feed.firstChild('empty')!.children, isEmpty);
  });

  test('html: void tags, unclosed p and li, lower-cased names, raw script', () {
    final doc = parseMarkup(
      '<HTML><head><title> Hi </title><style>a < b {}</style></head><body><p>one<p>two<br>three<ul><li>a<li>b</ul></body></HTML>',
      html: true,
    );
    expect(doc.title, 'Hi');
    final body = doc.descendantsNamed('body').single;
    expect(body.childrenNamed('p').length, 2);
    expect(body.childrenNamed('p').last.text, 'two three');
    expect(doc.descendantsNamed('li').map((e) => e.text), ['a', 'b']);
    expect(doc.descendantsNamed('style').single.rawText, 'a < b {}');
  });

  test('stray end tags and lone < never throw', () {
    final doc = parseMarkup('<a>1 < 2</b></a></zz>');
    expect(doc.root!.text, '1 < 2');
  });

  test('text collapses unicode white space', () {
    expect(collapseSpace('  a  \n b　c '), 'a b c');
    expect(decodeEntities('&lt;&#x41;&bogus;&#0;'), '<A&bogus;&#0;');
  });
}
