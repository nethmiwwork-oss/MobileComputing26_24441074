import 'package:flutter/material.dart';

import '../data/cloud_api.dart';
import '../widgets/format.dart';

class CreateSessionScreen extends StatefulWidget {
  const CreateSessionScreen({
    required this.lecturerId,
    required this.cloud,
    super.key,
  });

  final String lecturerId;
  final SessionCloud cloud;

  @override
  State<CreateSessionScreen> createState() => _CreateSessionScreenState();
}

class _CreateSessionScreenState extends State<CreateSessionScreen> {
  static const _durations = [5, 10, 15, 30, 60, 120];

  final _form = GlobalKey<FormState>();
  final _subject = TextEditingController();
  int _minutes = 15;

  /// Null means "now", decided when the session is created.
  DateTime? _start;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _start ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 180)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start ?? now),
    );
    if (time == null || !mounted) return;
    setState(
      () => _start = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _create() async {
    if (_busy || !_form.currentState!.validate()) return;
    final start = _start ?? DateTime.now();
    final expiry = start.add(Duration(minutes: _minutes));
    if (expiry.isBefore(DateTime.now())) {
      setState(() => _error = 'This session would already be over.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await widget.cloud.createSession(
        subject: _subject.text.trim(),
        lecturerId: widget.lecturerId,
        sessionDate: start,
        expiryTime: expiry,
      );
      if (mounted) Navigator.pop(context, session);
    } on CloudException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.failure == CloudFailure.unavailable
            ? 'Creating a session needs an internet connection.'
            : 'The session could not be created. ${e.message}.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final start = _start;
    return Scaffold(
      appBar: AppBar(title: const Text('New session')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TextFormField(
                controller: _subject,
                decoration: const InputDecoration(
                  labelText: 'Subject',
                  hintText: 'Mobile Computing, Lecture 1',
                ),
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
                validator: (value) =>
                    value!.trim().isEmpty ? 'Enter the subject' : null,
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Starts'),
                subtitle: Text(start == null ? 'Now' : formatDateTime(start)),
                trailing: TextButton(
                  onPressed: _pickStart,
                  child: const Text('Change'),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: _minutes,
                decoration: const InputDecoration(
                  labelText: 'Students can scan for',
                ),
                items: [
                  for (final minutes in _durations)
                    DropdownMenuItem(
                      value: minutes,
                      child: Text('$minutes minutes'),
                    ),
                ],
                onChanged: (value) => _minutes = value!,
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 32),
              FilledButton(
                onPressed: _busy ? null : _create,
                child: Text(_busy ? 'Creating session' : 'Create session'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
