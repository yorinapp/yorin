import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/html/dom.dart';
import 'package:yorin/sources/js/html/html_handles.dart';
import 'package:yorin/sources/js/html/html_parser.dart';
import 'package:yorin/sources/js/html/selector.dart';

const _page = '''
<!DOCTYPE html>
<html lang="en"><head><title>Test &amp; Page</title>
<meta name="og:image" content="/cover.png">
<script>var data = {"a": "<b>"};</script></head>
<body class="home">
<div id="list">
  <div class="card featured"><a class="title" href="/manga/1">  First&nbsp;Title </a><img data-src="/c/1.png"></div>
  <div class="card"><a class="title" href="https://other.test/manga/2">Second</a><span>Status: Ongoing</span></div>
  <div class="card locked"><a class="title" href="/manga/3">Third<br>line</a></div>
</div>
<ul><li>one<li>two<li class="last">three</ul>
<p>Para one<p>Para <b>two</b>
<table><tr><td>a<td>b<tr><td>c</table>
<!-- note -->
<div class="empty"> </div>
<textarea name="t">x &lt; y</textarea>
<input value="v">
</body></html>
''';

void main() {
  final doc = parseHtml(_page, baseUri: 'https://manga.example.test/browse');

  List<String> texts(String css) => select(doc, css).map((e) => e.text()).toList();

  group('parser', () {
    test('builds html > head + body and decodes entities', () {
      expect(doc.children.single.tag, 'html');
      expect(select(doc, 'head > title').single.text(), 'Test & Page');
      expect(select(doc, 'body').single.hasClass('HOME'), isTrue);
    });

    test('keeps script contents as data, not text', () {
      final script = selectFirst(doc, 'script')!;
      expect(script.data(), 'var data = {"a": "<b>"};');
      expect(script.text(), '');
      expect(doc.text(), isNot(contains('var data')));
    });

    test('closes implied end tags for li, p and table cells', () {
      expect(texts('ul > li'), ['one', 'two', 'three']);
      expect(texts('body > p'), ['Para one', 'Para two']);
      expect(texts('tr').length, 2);
      expect(texts('td'), ['a', 'b', 'c']);
    });

    test('decodes RCDATA in textarea and reads form values', () {
      expect(selectFirst(doc, 'textarea')!.val(), 'x < y');
      expect(selectFirst(doc, 'input')!.val(), 'v');
    });

    test('unclosed and stray tags do not lose content', () {
      final broken = parseHtml('<div><span>a</div></span><p>b</em>c');
      expect(select(broken, 'div > span').single.text(), 'a');
      expect(select(broken, 'p').single.text(), 'bc');
    });

    test('self-closing tags close at once, as in Jsoup', () {
      final fragment = parseHtml('<div/><span>x</span>');
      expect(select(fragment, 'div > span'), isEmpty);
    });
  });

  group('text', () {
    test('text normalises whitespace and nbsp, ownText skips children', () {
      final link = selectFirst(doc, 'a.title')!;
      expect(link.text(), 'First Title');
      expect(selectFirst(doc, '.locked a')!.text(), 'Third line');
      expect(selectFirst(doc, '.locked a')!.wholeText(), 'Third\nline');
      expect(parseHtml('<p>Own <b>child</b> text</p>').children.first.text(), 'Own child text');
      expect(selectFirst(parseHtml('<p>Own <b>child</b> text</p>'), 'p')!.ownText(), 'Own text');
    });

    test('block elements are separated by a space', () {
      expect(selectFirst(parseHtml('<div><p>a</p><p>b</p></div>'), 'div')!.text(), 'a b');
      // Jsoup's inline tags: options run together.
      expect(selectFirst(parseHtml('<select><option>a</option><option>b</option></select>'), 'select')!.text(), 'ab');
    });
  });

  group('attributes', () {
    test('attr, abs: prefix, absUrl and hasAttr', () {
      final img = selectFirst(doc, 'img')!;
      expect(img.attr('data-src'), '/c/1.png');
      expect(img.attr('abs:data-src'), 'https://manga.example.test/c/1.png');
      expect(img.absUrl('data-src'), 'https://manga.example.test/c/1.png');
      expect(img.absUrl('missing'), '');
      expect(img.hasAttr('DATA-SRC'), isTrue);
      expect(img.attr('missing'), '');
    });
  });

  group('selectors', () {
    test('tags, ids, classes and combinators', () {
      expect(select(doc, '#list > div.card').length, 3);
      expect(select(doc, 'div.card.featured a').single.attr('href'), '/manga/1');
      expect(select(doc, '.featured + .card a').single.text(), 'Second');
      expect(select(doc, '.featured ~ div').length, 2);
      expect(select(doc, 'a.title, span').length, 4);
    });

    test('attribute operators are case-insensitive, ~= is a regex', () {
      expect(select(doc, 'a[href^=HTTPS]').single.text(), 'Second');
      expect(select(doc, r'a[href$=/3]').single.text(), 'Third line');
      expect(select(doc, 'a[href*=manga]').length, 3);
      expect(select(doc, 'meta[name=og:image]').single.attr('content'), '/cover.png');
      expect(select(doc, r'a[href~=/manga/\d$]').length, 3);
      expect(select(doc, '[^data-]').single.tag, 'img');
      expect(select(doc, 'div.card[class!=card]').length, 2);
    });

    test(':has, :not and relative selectors', () {
      expect(select(doc, 'div.card:has(span)').single.text(), contains('Second'));
      expect(select(doc, 'div.card:not(.locked)').length, 2);
      expect(select(doc, 'div.card:not(:has(img))').length, 2);
      expect(select(doc, '#list:has(> div.card)').length, 1);
      expect(select(doc, 'div.featured:has(+ div)').length, 1);
      expect(select(selectFirst(doc, '#list')!, '> div').length, 3);
    });

    test(':contains and friends follow Jsoup', () {
      expect(select(doc, 'span:contains(status)').single.text(), 'Status: Ongoing');
      expect(select(doc, 'div.card:contains(ongoing)').length, 1);
      expect(select(doc, 'script:containsData(var data)').length, 1);
      expect(select(doc, 'a:containsOwn(Third)').length, 1);
      expect(select(doc, r'span:matches((?i)status:\s+ongoing)').length, 1);
      expect(select(doc, 'a:matchesOwn(^Sec)').length, 1);
    });

    test('index and structural pseudo-classes', () {
      expect(texts('li:eq(1)'), ['two']);
      expect(texts('li:lt(1)'), ['one']);
      expect(texts('li:gt(0)'), ['two', 'three']);
      expect(texts('li:first-child'), ['one']);
      expect(texts('li:last-child'), ['three']);
      expect(texts('li:nth-child(2n+1)'), ['one', 'three']);
      expect(texts('li:nth-last-child(1)'), ['three']);
      expect(select(doc, 'div.empty:empty').length, 1);
      expect(select(doc, ':root').single.tag, 'html');
    });

    test('select includes the context element itself, as Jsoup does', () {
      final card = selectFirst(doc, '.featured')!;
      expect(select(card, 'div').single, same(card));
    });

    test('a bad selector is an error', () {
      expect(() => select(doc, 'div:unknown'), throwsFormatException);
      expect(() => select(doc, 'div['), throwsFormatException);
    });
  });

  group('handles', () {
    test('parse, select and walk by handle; clear frees them', () {
      final handles = HtmlHandles();
      final root = handles.parse(_page, 'https://manga.example.test/x');
      final cards = handles.call('select', root, 'div.card') as List<int>;
      expect(cards, hasLength(3));
      final link = handles.call('selectFirst', cards.first, 'a') as int;
      expect(handles.call('attr', link, 'abs:href'), 'https://manga.example.test/manga/1');
      expect(handles.call('selectFirst', cards.first, 'video'), -1);
      final parent = handles.call('parent', link, null) as int;
      expect(handles.call('hasClass', parent, 'featured'), isTrue);
      expect(handles.call('location', link, null), 'https://manga.example.test/x');
      handles.clear();
      expect(() => handles.call('text', link, null), throwsStateError);
    });
  });

  test('outerHtml serialises the element', () {
    final element = selectFirst(parseHtml('<p class="a">x &amp; <br>y</p>'), 'p')!;
    expect(element.outerHtml(), '<p class="a">x &amp; <br>y</p>');
    expect(element.html(), 'x &amp; <br>y');
    expect(normaliseWhitespace('  a \n b '), 'a b');
  });
}
