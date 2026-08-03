import 'package:shared_preferences/shared_preferences.dart';

/// Persists the app settings — the Zenoh endpoint — over [SharedPreferences].
///
/// Plain Dart only — no `package:zenoh_dart`. The connection view model loads
/// the endpoint at startup (defaulting to [defaultEndpoint] when none is saved)
/// and saves it back when the user changes it.
class SettingsRepository {
  /// Creates a repository backed by the given [SharedPreferences].
  SettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  static const String _endpointKey = 'connect_endpoint';

  /// The endpoint used when nothing has been persisted yet.
  static const String defaultEndpoint = 'tcp/localhost:7447';

  /// Loads the saved endpoint, or [defaultEndpoint] if none is stored.
  ///
  /// [SharedPreferences] reads are synchronous, so this is sync — no
  /// decorative `Future` (saves stay `Future`: writes really are async).
  String loadEndpoint() {
    return _prefs.getString(_endpointKey) ?? defaultEndpoint;
  }

  /// Persists [endpoint] as the endpoint to connect to.
  Future<void> saveEndpoint(String endpoint) async {
    await _prefs.setString(_endpointKey, endpoint);
  }
}
