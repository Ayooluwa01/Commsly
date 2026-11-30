import 'package:commsly/features/providers/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the first-launch tutorial has been completed.
class OnboardingNotifier extends Notifier<bool> {
  static const key = 'onboarding_done';

  @override
  bool build() => ref.read(sharedPreferencesProvider).getBool(key) ?? false;

  Future<void> complete() async {
    state = true;
    await ref.read(sharedPreferencesProvider).setBool(key, true);
  }
}

final onboardingDoneProvider = NotifierProvider<OnboardingNotifier, bool>(
  OnboardingNotifier.new,
);
