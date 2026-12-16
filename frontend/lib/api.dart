import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

/// Polls the Python backend every second and notifies the screens.
class Network extends ChangeNotifier {
  static const base = String.fromEnvironment('API',
      defaultValue: 'http://127.0.0.1:8000');

  NetworkState? state;
  bool offline = false;
  Timer? _timer;
  bool _busy = false;
  bool _disposed = false;
  String? _token;
  String role = '';
  String userName = '';

  bool get signedIn => _token != null;
  bool get canRepair => role == 'employee';

  Map<String, String> get _auth => {'Authorization': 'Bearer $_token'};

  /// Returns null on success, otherwise a message to show.
  Future<String?> login(String asRole, String name, String password) async {
    try {
      final r = await http
          .post(Uri.parse('$base/login'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(
                  {'role': asRole, 'name': name, 'password': password}))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode == 401) return 'Wrong role or password';
      if (r.statusCode != 200) return 'Sign in failed (HTTP ${r.statusCode})';
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      _token = j['token'] as String;
      role = j['role'] as String;
      userName = j['name'] as String;
      state = null;
      offline = false;
      notifyListeners();
      return null;
    } catch (e) {
      return 'Could not reach the backend';
    }
  }

  void logout() {
    stop();
    _token = null; // state stays, so open screens can still draw while closing
    notifyListeners();
  }

  void stop() => _timer?.cancel();

  void start() {
    _timer?.cancel();
    refresh();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => refresh());
  }

  Future<void> refresh() async {
    if (_busy || !signedIn) return;
    _busy = true;
    try {
      final r = await http
          .get(Uri.parse('$base/dashboard/state'), headers: _auth)
          .timeout(const Duration(seconds: 3));
      if (r.statusCode == 401) {
        logout(); // session expired, or the backend restarted
        return;
      }
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      state = NetworkState.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
      offline = false;
    } catch (e) {
      debugPrint('Refresh failed: $e');
      offline = true; // keep the last data on screen, but say it is stale
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Searches the leak log on the backend (newest first). Every word in
  /// [query] must match the zone, status, person, description or date.
  /// Returns null if the search could not be done.
  Future<List<LeakEvent>?> searchEvents(String query) async {
    if (!signedIn) return null;
    try {
      final r = await http
          .get(
              Uri.parse('$base/dashboard/events')
                  .replace(queryParameters: {'q': query}),
              headers: _auth)
          .timeout(const Duration(seconds: 5));
      if (r.statusCode == 401) {
        logout();
        return null;
      }
      if (r.statusCode != 200) return null;
      return (jsonDecode(r.body) as List)
          .map((e) => LeakEvent.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Search failed: $e');
      return null;
    }
  }

  /// Returns null on success, otherwise a message to show.
  Future<String?> post(String path, [Map<String, dynamic>? body]) async {
    try {
      final r = await http
          .post(Uri.parse('$base$path'),
              headers: {
                ..._auth,
                if (body != null) 'Content-Type': 'application/json',
              },
              body: body == null ? null : jsonEncode(body))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode == 401) {
        logout();
        return 'Please sign in again';
      }
      await refresh();
      if (r.statusCode == 200) return null;
      return 'Request failed: ${(jsonDecode(r.body) as Map<String, dynamic>)['detail']}';
    } catch (e) {
      return 'Could not reach the backend';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
