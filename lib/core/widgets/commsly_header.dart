import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/core/widgets/logo.dart';
import 'package:commsly/features/providers/display_name_provider.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The Commsly brand bar shown at the top of the main tabs: logo and
/// wordmark, plus a settings button and the user's avatar.
class CommslyHeader extends ConsumerWidget {
  /// Hide the settings shortcut on the Settings screen itself.
  final bool showSettings;

  const CommslyHeader({super.key, this.showSettings = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider);

    return Row(
      children: [
        const Logo(),
        const SizedBox(width: 6),
        RichText(
          text: TextSpan(
            style: AppTextStyling.headlineLarge.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
            children: const [
              TextSpan(text: 'Comms'),
              TextSpan(
                text: 'ly',
                style: TextStyle(color: AppColors.primary),
              ),
            ],
          ),
        ),
        const Spacer(),
        if (showSettings) ...[
          Material(
            color: context.colors.softBlue,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: () => context.go(Routenames.settings),
              customBorder: const CircleBorder(),
              child: const SizedBox(
                width: 42,
                height: 42,
                child: Icon(
                  Icons.settings_outlined,
                  color: AppColors.primary,
                  size: 23,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        InkWell(
          onTap: showSettings ? () => context.go(Routenames.settings) : null,
          borderRadius: BorderRadius.circular(100),
          child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              gradient: AppColors.primaryGradient,
              shape: BoxShape.circle,
            ),
            child: name == null
                ? const Icon(
                    Icons.person_rounded,
                    color: Colors.white,
                    size: 22,
                  )
                : Text(
                    _initials(name),
                    style: AppTextStyling.bodyLarge.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

/// Bottom space for scrollable tab content so the floating bottom nav
/// never covers the last item. The shell's Scaffold (extendBody) puts the
/// nav's height into the bottom padding.
double bottomNavInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + 24;
