import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/account_session.dart';
import 'package:yorin/data/account/plugins/secure_token_store.dart';

/// One keychain service: read, write and delete by key.
class _FakeStorage implements FlutterSecureStorage {
  final values = <String, String>{};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    switch (invocation.memberName) {
      case #read:
        return Future<String?>.value(values[key]);
      case #write:
        final value = invocation.namedArguments[#value] as String?;
        if (value == null) {
          values.remove(key);
        } else {
          values[key!] = value;
        }
        return Future<void>.value();
      case #delete:
        values.remove(key);
        return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

/// What the native `KeychainTokenStore` saved: Swift's default `JSONEncoder`, the date in seconds since 2001, nil
/// optionals left out, `/` escaped.
const _nativeJson =
    '{"accessToken":"acc","refreshToken":"ref","expiresAt":787708800.5,"userID":"u-1","email":"a@b.c",'
    '"providerAvatar":"https:\\/\\/x.test\\/a.png"}';

void main() {
  test('decodes the native session with the reference-date expiry', () {
    final session = SecureTokenStore.decodeNative(_nativeJson)!;
    expect(session.accessToken, 'acc');
    expect(session.refreshToken, 'ref');
    expect(session.userId, 'u-1');
    expect(session.email, 'a@b.c');
    expect(session.providerName, isNull);
    expect(session.providerAvatar, 'https://x.test/a.png');
    // 787708800.5 s after 2001-01-01 is 2025-12-18T00:00:00.5Z.
    expect(session.expiresAt.toUtc(), DateTime.utc(2025, 12, 18, 0, 0, 0, 500));
    expect(SecureTokenStore.decodeNative('{"accessToken":"a"}'), isNull);
    expect(SecureTokenStore.decodeNative('not json'), isNull);
    expect(SecureTokenStore.decodeNative(null), isNull);
  });

  test('moves the native Keychain session into the store once', () async {
    final storage = _FakeStorage();
    final native = _FakeStorage()..values['session'] = _nativeJson;
    final store = SecureTokenStore(storage: storage, nativeStorage: native);

    final session = await store.load();
    expect(session?.userId, 'u-1');
    expect(native.values, isEmpty, reason: 'the native item is removed once moved');
    expect(AccountSession.decode(storage.values['yorin.account.session']), session);

    // The next launch reads the new store.
    expect(await SecureTokenStore(storage: storage, nativeStorage: _FakeStorage()).load(), session);
  });

  test('the store wins over the native item, and signing out removes both', () async {
    final storage = _FakeStorage();
    final native = _FakeStorage()..values['session'] = _nativeJson;
    final store = SecureTokenStore(storage: storage, nativeStorage: native);
    final mine = AccountSession(
      accessToken: 'new',
      refreshToken: 'r',
      expiresAt: DateTime.fromMillisecondsSinceEpoch(1000),
      userId: 'u-2',
    );
    storage.values['yorin.account.session'] = mine.encode();
    expect(await store.load(), mine);

    await store.save(null);
    expect(storage.values, isEmpty);
    expect(native.values, isEmpty, reason: 'a signed-out device must not come back signed in as the native session');
    expect(await store.load(), isNull);
  });
}
