import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/account_session.dart';

void main() {
  group('AccountConfig.parse', () {
    test('reads an xcconfig value as Xcode expands it', () {
      final config = AccountConfig.parse(r'https:/$()/abc.supabase.co', 'sb_publishable_x');
      expect(config?.baseUrl.toString(), 'https://abc.supabase.co');
      expect(config?.endpoint('auth/v1/authorize').toString(), 'https://abc.supabase.co/auth/v1/authorize');
    });

    test('adds https to a bare host and keeps a full URL', () {
      expect(AccountConfig.parse('abc.supabase.co', 'k')?.baseUrl.toString(), 'https://abc.supabase.co');
      expect(AccountConfig.parse('http://localhost:54321', 'k')?.baseUrl.toString(), 'http://localhost:54321');
    });

    test('is null while the URL or key is empty', () {
      expect(AccountConfig.parse('', 'k'), isNull);
      expect(AccountConfig.parse('abc.supabase.co', ' '), isNull);
    });
  });

  group('tool/build_defines.sh', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('defines'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('turns the iOS xcconfigs into dart-define files without printing values', () async {
      final ios = Directory('${temp.path}/ios')..createSync();
      Directory('${ios.path}/Config').createSync();
      File('${ios.path}/Config/Account.local.xcconfig').writeAsStringSync(
        '// comment\nYORIN_ACCOUNT_URL = https:/\$()/abc.supabase.co // trailing\nYORIN_ACCOUNT_KEY = sb_publishable_secret\n',
      );
      File('${ios.path}/Secrets.xcconfig').writeAsStringSync('TMDB_READ_TOKEN = tmdb-secret\n');
      File('${ios.path}/Config/Friends.local.xcconfig').writeAsStringSync(
        'FRIENDS_SUPABASE_URL = league.supabase.co\nFRIENDS_SUPABASE_KEY = league-secret\n',
      );
      final out = Directory('${temp.path}/out')..createSync();
      final result = await Process.run('bash', [
        'tool/build_defines.sh',
      ], environment: {'YORIN_IOS_DIR': ios.path, 'YORIN_DEFINES_OUT': out.path});
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final printed = '${result.stdout}${result.stderr}';
      expect(printed, isNot(contains('secret')));
      expect(printed, isNot(contains('supabase.co')));

      final plain = jsonDecode(File('${out.path}/dart_defines.local.json').readAsStringSync()) as Map;
      expect(plain, {
        'YORIN_ACCOUNT_URL': 'https://abc.supabase.co',
        'YORIN_ACCOUNT_KEY': 'sb_publishable_secret',
        'TMDB_READ_TOKEN': 'tmdb-secret',
      });
      expect(AccountConfig.parse(plain['YORIN_ACCOUNT_URL'] as String, plain['YORIN_ACCOUNT_KEY'] as String), isNotNull);

      final friends = jsonDecode(File('${out.path}/dart_defines.friends.local.json').readAsStringSync()) as Map;
      expect(friends['FRIENDS_SUPABASE_URL'], 'league.supabase.co');
      expect(friends['FRIENDS_SUPABASE_KEY'], 'league-secret');
      expect(friends['YORIN_SOCIAL'], 'true');
      expect(friends['YORIN_ACCOUNT_URL'], 'https://abc.supabase.co');
    });

    test('leaves the keys empty without the files', () async {
      final out = Directory('${temp.path}/out')..createSync();
      final result = await Process.run('bash', [
        'tool/build_defines.sh',
      ], environment: {'YORIN_IOS_DIR': '${temp.path}/missing', 'YORIN_DEFINES_OUT': out.path});
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final plain = jsonDecode(File('${out.path}/dart_defines.local.json').readAsStringSync()) as Map;
      expect(plain['YORIN_ACCOUNT_URL'], '');
    });
  });
}
