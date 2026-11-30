import 'package:commsly/core/router/appRouter.dart';
import 'package:commsly/features/providers/onboarding_provider.dart';
import 'package:commsly/features/providers/theme_provider.dart';
import 'package:commsly/themes/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> bootstrap() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();

  // Keep the native splash up until startup work is done.
  FlutterNativeSplash.preserve(widgetsBinding: binding);

  // Portrait only (also set natively so launch never rotates).
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final prefs = await SharedPreferences.getInstance();

  // Read the saved theme before the first frame so there's no flash.
  const storage = FlutterSecureStorage();
  final themeMode = await ThemeNotifier.load(storage);

  final router = createAppRouter(
    showWelcome: prefs.getBool(OnboardingNotifier.key) != true,
  );

  FlutterNativeSplash.remove();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        secureStorageProvider.overrideWithValue(storage),
        initialThemeModeProvider.overrideWithValue(themeMode),
      ],
      child: CommslyApp(router: router),
    ),
  );
}

class CommslyApp extends ConsumerWidget {
  final GoRouter router;

  const CommslyApp({super.key, required this.router});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Commsly',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      // ThemeMode.system follows the phone's setting.
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        final dark =
            themeMode == ThemeMode.dark ||
            (themeMode == ThemeMode.system &&
                MediaQuery.platformBrightnessOf(context) == Brightness.dark);

        // Light status/nav bar icons on dark backgrounds and vice versa.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
              ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
