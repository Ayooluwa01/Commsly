import 'package:commsly/features/providers/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The name other members see in rooms. Null until the user sets one.
class DisplayNameNotifier extends Notifier<String?> {
  static const _key = 'display_name';
  static const maxLength = 24;

  @override
  String? build() {
    final saved = ref.read(sharedPreferencesProvider).getString(_key)?.trim();
    return (saved == null || saved.isEmpty) ? null : saved;
  }

  /// Returns an error message, or null when the name was saved.
  static String? validate(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Enter a display name';
    if (name.length < 2) return 'Use at least 2 characters';
    if (name.length > maxLength) return 'Use $maxLength characters or fewer';
    return null;
  }

  Future<void> setName(String value) async {
    final name = value.trim();
    if (validate(name) != null) return;
    state = name;
    await ref.read(sharedPreferencesProvider).setString(_key, name);
  }
}

final displayNameProvider = NotifierProvider<DisplayNameNotifier, String?>(
  DisplayNameNotifier.new,
);
