import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../experiments/experiment_result.dart';
import '../experiments/experiment_runner.dart';
import '../services/connectivity_monitor.dart';
import '../widgets/format.dart';

/// Runs the experiments of the report and exports their measurements.
class ExperimentsScreen extends StatefulWidget {
  const ExperimentsScreen({
    required this.runner,
    required this.connectivity,
    super.key,
  });

  final ExperimentRunner runner;
  final ConnectivityMonitor connectivity;

  @override
  State<ExperimentsScreen> createState() => _ExperimentsScreenState();
}

class _ExperimentsScreenState extends State<ExperimentsScreen> {
  List<ExperimentResult> _results = [];
  String? _progress;
  String? _error;

  bool get _busy => _progress != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(widget.runner.close());
    super.dispose();
  }

  Future<void> _load() async {
    final results = await widget.runner.results();
    if (mounted) setState(() => _results = results);
  }

  void _showProgress(String text) {
    if (mounted) setState(() => _progress = text);
  }

  Future<void> _run(Future<void> Function(String network) experiment) async {
    setState(() {
      _progress = 'Starting';
      _error = null;
    });
    try {
      final network = await widget.connectivity.networkName();
      if (network == null) {
        throw const ExperimentException(
          'Connect to the internet first. The outage is simulated by the app.',
        );
      }
      await experiment(network);
    } on Exception catch (e) {
      _error = '$e';
    }
    await _load();
    if (mounted) setState(() => _progress = null);
  }

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(text: ExperimentResult.toCsv(_results)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied. Save it as results.csv.')),
    );
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete all measurements?'),
        content: const Text('Copy the CSV first if you still need them.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.runner.clearResults();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final runner = widget.runner;
    final theme = Theme.of(context);
    return PopScope(
      // Leaving in the middle would close the database under the experiment.
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Experiments')),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Results are labelled with the network in use. Run the first '
                'two on Wi-Fi, then switch to mobile data and run them again.',
              ),
            ),
            _ExperimentTile(
              title: 'Synchronization time',
              description: '10, 20, 50 and 100 records, 3 trials each',
              onRun: _busy
                  ? null
                  : () => _run(
                      (network) => runner.runSyncTime(network, _showProgress),
                    ),
            ),
            _ExperimentTile(
              title: 'Network response latency',
              description: 'Single uploads, 3 trials',
              onRun: _busy
                  ? null
                  : () => _run(
                      (network) => runner.runLatency(network, _showProgress),
                    ),
            ),
            _ExperimentTile(
              title: 'Offline reliability',
              description: '20 records with, without and after an outage',
              onRun: _busy
                  ? null
                  : () => _run((_) => runner.runReliability(_showProgress)),
            ),
            if (_progress != null) ...[
              const LinearProgressIndicator(),
              ListTile(title: Text(_progress!)),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    count(_results.length, 'measurement'),
                    style: theme.textTheme.titleMedium,
                  ),
                  TextButton(
                    onPressed: _busy || _results.isEmpty ? null : _copy,
                    child: const Text('Copy CSV'),
                  ),
                  TextButton(
                    onPressed: _busy || _results.isEmpty ? null : _clear,
                    child: const Text('Delete'),
                  ),
                ],
              ),
            ),
            for (final result in _results.reversed) _ResultTile(result),
          ],
        ),
      ),
    );
  }
}

class _ExperimentTile extends StatelessWidget {
  const _ExperimentTile({
    required this.title,
    required this.description,
    required this.onRun,
  });

  final String title;
  final String description;
  final VoidCallback? onRun;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: Text(description),
    trailing: OutlinedButton(onPressed: onRun, child: const Text('Run')),
  );
}

class _ResultTile extends StatelessWidget {
  const _ResultTile(this.result);

  final ExperimentResult result;

  @override
  Widget build(BuildContext context) {
    final time = result.timeMs;
    return ListTile(
      dense: true,
      title: Text(switch (result.experiment) {
        ExperimentResult.syncTime =>
          'Sync of ${count(result.records, 'record')}',
        ExperimentResult.latency => 'Latency',
        _ => result.condition,
      }),
      subtitle: Text(
        result.experiment == ExperimentResult.reliability
            ? 'Trial ${result.trial}'
            : '${result.condition}, trial ${result.trial}',
      ),
      trailing: Text(
        time == null
            ? '${result.retained} of ${result.records}'
            : '${time.toStringAsFixed(0)} ms',
      ),
    );
  }
}
