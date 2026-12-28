import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_attendance/models/qr_payload.dart';

import 'support/test_data.dart';

void main() {
  test('a session survives the trip through a QR code', () {
    final decoded = QrPayload.decode(QrPayload.encode(session()));
    expect(decoded!.toMap(), session().toMap());
  });

  group('codes that are not ours are refused:', () {
    Map<String, Object?> valid() =>
        jsonDecode(QrPayload.encode(session())) as Map<String, Object?>;

    final cases = <String, String>{
      'empty text': '',
      'a web address': 'https://example.com',
      'a number': '42',
      'a list': '[]',
      'another app': jsonEncode({...valid(), 't': 'other'}),
      'a newer version': jsonEncode({...valid(), 'v': 2}),
      'a missing field': jsonEncode(valid()..remove('exp')),
      'a wrong type': jsonEncode({...valid(), 'start': 'today'}),
      'a path in the id': jsonEncode({...valid(), 'id': 'a/b'}),
      'an end before the start': jsonEncode({...valid(), 'exp': 1}),
      'an impossible date': jsonEncode({
        ...valid(),
        'exp': 9000000000000000000,
      }),
    };
    cases.forEach((name, raw) {
      test(name, () => expect(QrPayload.decode(raw), isNull));
    });
  });
}
