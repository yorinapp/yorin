import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/cookie_store.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1);
  final url = Uri.parse('https://www.example.org/books/1');

  test('parses Set-Cookie attributes', () {
    final cookie = CookieStore.parseSetCookie(
      'id=42; Domain=.example.org; Path=/books; Secure; HttpOnly; Max-Age=60',
      url,
      now: now,
    )!;
    expect(cookie.name, 'id');
    expect(cookie.value, '42');
    expect(cookie.domain, 'example.org');
    expect(cookie.hostOnly, isFalse);
    expect(cookie.path, '/books');
    expect(cookie.secure, isTrue);
    expect(cookie.httpOnly, isTrue);
    expect(cookie.expires, now.add(const Duration(seconds: 60)));
  });

  test('matches domains, paths and expiry', () {
    final store = CookieStore.memory(now: () => now);
    store.saveFromResponse(url, ['a=1; Domain=example.org; Path=/', 'b=2; Path=/books', 'c=3; Max-Age=0']);
    expect(store.values(Uri.parse('https://cdn.example.org/x')), {'a': '1'});
    expect(store.values(Uri.parse('https://www.example.org/books/2')), {'a': '1', 'b': '2'});
    expect(store.header(Uri.parse('https://other.org/')), isEmpty);
  });

  test('host-only cookies stay on their host', () {
    final store = CookieStore.memory(now: () => now)..saveFromResponse(url, ['h=1']);
    expect(store.values(url), {'h': '1'});
    expect(store.values(Uri.parse('https://sub.www.example.org/')), isEmpty);
  });

  test('remove, removeDomain and removeAll', () {
    final store = CookieStore.memory(now: () => now)
      ..setAll([('a', '1'), ('b', '2')], domain: 'example.org')
      ..setAll([('c', '3')], domain: 'other.org');
    store.remove('a', url);
    expect(store.values(url), {'b': '2'});
    store.removeDomain('example.org');
    expect(store.values(url), isEmpty);
    store.removeAll();
    expect(store.all, isEmpty);
  });

  test('JSON round trip', () {
    final cookie = CookieStore.parseSetCookie('x=y; Path=/; Secure', url, now: now)!;
    final back = StoredCookie.fromJson(cookie.toJson())!;
    expect(back.name, 'x');
    expect(back.domain, cookie.domain);
    expect(back.secure, isTrue);
  });
}
