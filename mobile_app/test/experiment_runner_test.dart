import 'package:flutter_test/flutter_test.dart';
import 'package:smart_attendance/experiments/experiment_result.dart';
import 'package:smart_attendance/experiments/experiment_runner.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_cloud.dart';
import 'support/test_data.dart';

void main() {
  late TestDatabase db;
  late FakeCloud cloud;
  late ExperimentRunner runner;

  setUp(() async {
    db = await TestDatabase.create();
    cloud = FakeCloud();
    runner = ExperimentRunner(
      factory: databaseFactoryFfi,
      path: db.experimentPath,
      cloud: cloud,
      studentId: 'student1',
      outageTimeout: const Duration(milliseconds: 100),
    );
  });
  tearDown(() async {
    await runner.close();
    await db.dispose();
  });

  test('synchronization time: 3 trials of every size', () async {
    await runner.runSyncTime('Wi-Fi', (_) {});
    final results = await runner.results();
    expect(results, hasLength(12));
    expect(results.map((r) => r.records).toSet(), {10, 20, 50, 100});
    expect(results.every((r) => r.timeMs! > 0), isTrue);
    expect(results.every((r) => r.retained == r.records), isTrue);
    expect(cloud.records, isEmpty, reason: 'it cleans up after itself');
  });

  test('a failed run saves nothing', () async {
    cloud.online = false;
    await expectLater(
      runner.runSyncTime('Wi-Fi', (_) {}),
      throwsA(isA<ExperimentException>()),
    );
    expect(await runner.results(), isEmpty);
  });

  test('latency: a second run continues the trial numbers', () async {
    await runner.runLatency('Wi-Fi', (_) {});
    await runner.runLatency('Wi-Fi', (_) {});
    await runner.runLatency('Mobile data', (_) {});
    final results = await runner.results();
    expect(results.map((r) => r.trial), [1, 2, 3, 4, 5, 6, 1, 2, 3]);
  });

  test('reliability: three scenarios, then the network is on again', () async {
    await runner.runReliability((_) {});
    final results = await runner.results();
    expect(results.map((r) => r.condition), [
      'Normal connectivity',
      'No connectivity',
      'Reconnection and synchronization',
    ]);
    expect(results.every((r) => r.retained == 20), isTrue);
    expect(results.every((r) => r.duplicates == 0), isTrue);
    expect(cloud.online, isTrue);
  });

  test('CSV has a header and one line per result', () async {
    await runner.runReliability((_) {});
    final csv = ExperimentResult.toCsv(await runner.results());
    final lines = csv.trim().split('\n');
    expect(lines, hasLength(4));
    expect(lines.first, startsWith('experiment,condition,records,trial'));
    expect(lines[1], startsWith('reliability,Normal connectivity,20,1,,20,0,'));
  });
}
