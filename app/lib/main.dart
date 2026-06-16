import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zenoh_direct/app.dart';
import 'package:flutter_zenoh_direct/providers/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Application entry point: initialises [SharedPreferences] and launches the
/// app inside a [ProviderScope] with the required overrides.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: const MainApp(),
    ),
  );
}
