import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'Override sharedPreferencesProvider during bootstrap.',
  );
});

final secureStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(),
);

/// The theme saved on the device, read once at startup so the first frame
/// already uses it. Overridden in bootstrap.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.system);

/// Light, dark, or follow the device (the default). Saved in secure
/// storage.
class ThemeNotifier extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  /// Reads the saved choice; anything missing or unreadable means System.
  static Future<ThemeMode> load(FlutterSecureStorage storage) async {
    try {
      return _parse(await storage.read(key: _key));
    } catch (_) {
      return ThemeMode.system;
    }
  }

  static ThemeMode _parse(String? value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  @override
  ThemeMode build() => ref.read(initialThemeModeProvider);

  Future<void> setTheme(ThemeMode mode) async {
    if (mode == state) return;
    state = mode;
    try {
      await ref.read(secureStorageProvider).write(key: _key, value: mode.name);
    } catch (_) {
      // Still applied for this session if storage is unavailable.
    }
  }

  /// Flips between light and dark, starting from what's on screen now.
  Future<void> toggle(Brightness current) =>
      setTheme(current == Brightness.dark ? ThemeMode.light : ThemeMode.dark);
}

final themeProvider = NotifierProvider<ThemeNotifier, ThemeMode>(
  ThemeNotifier.new,
);
