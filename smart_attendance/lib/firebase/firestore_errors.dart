import 'package:firebase_core/firebase_core.dart';

import '../data/cloud_api.dart';

/// Translates Firebase error codes into the failures the app understands.
CloudException toCloudException(FirebaseException e) => switch (e.code) {
  'unavailable' ||
  'deadline-exceeded' ||
  'network-request-failed' => const CloudException(
    CloudFailure.unavailable,
    'No connection to the cloud',
  ),
  'permission-denied' => const CloudException(
    CloudFailure.rejected,
    'The server refused this request',
  ),
  _ => CloudException(CloudFailure.other, e.message ?? e.code),
};
