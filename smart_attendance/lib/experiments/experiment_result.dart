/// One measured trial, as saved in SQLite and exported to CSV.
class ExperimentResult {
  const ExperimentResult({
    required this.experiment,
    required this.condition,
    required this.records,
    required this.trial,
    required this.retained,
    required this.measuredAt,
    this.timeMs,
    this.duplicates = 0,
  });

  factory ExperimentResult.fromMap(Map<String, Object?> map) =>
      ExperimentResult(
        experiment: map['experiment']! as String,
        condition: map['condition']! as String,
        records: map['records']! as int,
        trial: map['trial']! as int,
        timeMs: (map['time_ms'] as num?)?.toDouble(),
        retained: map['retained']! as int,
        duplicates: map['duplicates']! as int,
        measuredAt: DateTime.parse(map['measured_at']! as String),
      );

  static const syncTime = 'sync_time';
  static const latency = 'latency';
  static const reliability = 'reliability';

  final String experiment;
  final String condition;

  /// Records used in the trial. For reliability: attendance attempts.
  final int records;
  final int trial;
  final double? timeMs;

  /// Records found where they should be at the end of the trial.
  final int retained;
  final int duplicates;
  final DateTime measuredAt;

  Map<String, Object?> toMap() => {
    'experiment': experiment,
    'condition': condition,
    'records': records,
    'trial': trial,
    'time_ms': timeMs,
    'retained': retained,
    'duplicates': duplicates,
    'measured_at': measuredAt.toIso8601String(),
  };

  static String toCsv(List<ExperimentResult> results) {
    final lines = [
      'experiment,condition,records,trial,time_ms,retained,duplicates,'
          'measured_at',
      for (final r in results)
        r.toMap().values.map((value) => value ?? '').join(','),
    ];
    return '${lines.join('\n')}\n';
  }
}
