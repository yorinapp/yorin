import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/cloud_json.dart';
import 'package:yorin/data/account/setup/setup_plan.dart';
import 'package:yorin/data/account/setup/setup_row.dart';

/// `contracts/fixtures/sync/setup-plan-cases.json` against `SetupPlan.plan`: the same cases every app runs, whichever
/// platform each names.
void main() {
  final fixture =
      jsonDecode(File('../../contracts/fixtures/sync/setup-plan-cases.json').readAsStringSync()) as JsonMap;

  SetupPlatform platform(JsonMap json) {
    final os = switch (json['os']) {
      'ios' => SetupOs.ios,
      'android' => SetupOs.android,
      'desktop' => SetupOs.desktop,
      final other => throw StateError('unknown os $other'),
    };
    return SetupPlatform(os, installer: json['installer'] as String?);
  }

  List<Object> entries(Object? list) => [
    for (final e in (list as List?) ?? const []) '${(e as JsonMap)['key']}|${e['reason']}',
  ];

  List<Object> entriesOf(List<SetupPlanEntry> list) => [for (final e in list) '${e.key}|${e.reason}'];

  for (final raw in fixture['cases']! as List) {
    final c = raw as JsonMap;
    test(c['name'] as String, () {
      final local = c['local'] as JsonMap;
      final rows = [
        for (final r in c['rows']! as List)
          SetupRow(
            key: (r as JsonMap)['setup_key'] as String,
            kind: r['kind'] as String?,
            data: Map.of((r['data'] as Map?)?.cast<String, Object?>() ?? const {}),
            deleted: r['deleted'] == true,
          ),
      ];
      final result = SetupPlan.plan(
        rows,
        SetupLocal(
          installed: {...((local['installed'] as List?) ?? const []).cast<String>()},
          sources: {...((local['sources'] as List?) ?? const []).cast<String>()},
        ),
        platform(c['platform']! as JsonMap),
      );
      final expect_ = c['expect']! as JsonMap;
      expect(result.install, ((expect_['install'] as List?) ?? const []).cast<String>(), reason: 'install');
      expect(result.update, ((expect_['update'] as List?) ?? const []).cast<String>(), reason: 'update');
      expect(result.remove, ((expect_['remove'] as List?) ?? const []).cast<String>(), reason: 'remove');
      expect(result.later, ((expect_['later'] as List?) ?? const []).cast<String>(), reason: 'later');
      expect(entriesOf(result.needsUser), entries(expect_['needsUser']), reason: 'needsUser');
      expect(entriesOf(result.unavailable), entries(expect_['unavailable']), reason: 'unavailable');
      expect(entriesOf(result.failed), entries(expect_['failed']), reason: 'failed');
    });
  }
}
