import 'package:connectivity_plus/connectivity_plus.dart';

/// Tells the app when the phone joins or leaves a network.
///
/// Being on a network does not prove that the internet works, so this only
/// decides when to try a sync. The sync itself finds out if it succeeded.
class ConnectivityMonitor {
  final _connectivity = Connectivity();

  static bool _isOnline(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);

  Stream<bool> get online => _connectivity.onConnectivityChanged.map(_isOnline);

  Future<bool> isOnline() async =>
      _isOnline(await _connectivity.checkConnectivity());

  /// Name of the current network, used to label the experiments.
  Future<String?> networkName() async {
    final results = await _connectivity.checkConnectivity();
    if (results.contains(ConnectivityResult.wifi)) return 'Wi-Fi';
    if (results.contains(ConnectivityResult.mobile)) return 'Mobile data';
    if (results.contains(ConnectivityResult.ethernet)) return 'Ethernet';
    return _isOnline(results) ? 'Other' : null;
  }
}
