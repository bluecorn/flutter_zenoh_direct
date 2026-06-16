import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/repositories/settings_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SettingsRepository endpoint setting', () {
    test('defaults to tcp/localhost:7447 with empty storage', () async {
      SharedPreferences.setMockInitialValues({});
      final repository = SettingsRepository(
        await SharedPreferences.getInstance(),
      );

      expect(repository.loadEndpoint(), SettingsRepository.defaultEndpoint);
      expect(repository.loadEndpoint(), 'tcp/localhost:7447');
    });

    test('round-trips the endpoint through persistence', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await SettingsRepository(prefs).saveEndpoint('tcp/robot:7447');

      // A fresh repository over the same storage reads it back.
      final fresh = SettingsRepository(prefs);
      expect(fresh.loadEndpoint(), 'tcp/robot:7447');

      // The stored preference string is the raw endpoint.
      expect(prefs.getString('connect_endpoint'), 'tcp/robot:7447');
    });
  });
}
