import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/features/providers/display_name_provider.dart';
import 'package:commsly/features/providers/onboarding_provider.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class _Step {
  final IconData icon;
  final String title;
  final String body;
  final List<String> points;

  const _Step({
    required this.icon,
    required this.title,
    required this.body,
    this.points = const [],
  });
}

/// A short walkthrough in plain words, shown on first launch and from
/// Settings. Ends by asking for the user's display name.
class OnboardingScreen extends ConsumerStatefulWidget {
  /// Opened again from Settings: finishing goes back instead of Home.
  final bool replay;

  const OnboardingScreen({super.key, this.replay = false});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _steps = [
    _Step(
      icon: Icons.record_voice_over_rounded,
      title: 'Talk with your team, no internet needed',
      body:
          'Commsly works like a walkie-talkie app on your phone. '
          'It only needs everyone on the same Wi-Fi or phone hotspot.',
    ),
    _Step(
      icon: Icons.cell_tower_rounded,
      title: 'One phone is the server',
      body:
          'One person taps "Start a server". Their phone becomes the hub '
          'everyone connects to.',
      points: [
        'Everyone else taps "Join a server" and picks it from the list.',
        'Keep the server phone on and nearby. If it leaves, everyone '
            'is disconnected.',
      ],
    ),
    _Step(
      icon: Icons.groups_rounded,
      title: 'Rooms are talk groups',
      body:
          'Inside a server, people talk in rooms, for example "Camera" '
          'or "Security". Everyone in a room hears each other.',
      points: [
        'Anyone can create a room. You are put in it straight away.',
        'Tap "Join room" to step into an existing one.',
      ],
    ),
    _Step(
      icon: Icons.mic_rounded,
      title: 'Tap the mic to talk',
      body:
          'Tap the mic once and everyone in the room can hear you. '
          'Tap it again to mute. No need to hold it down.',
      points: [
        'Red mic: you are talking.',
        'Dark mic: you are muted, but you still hear everyone.',
      ],
    ),
    _Step(
      icon: Icons.volume_up_rounded,
      title: 'You hear one room at a time',
      body:
          'You can be in several rooms, but only one has sound. '
          'Tap "Listen here" on a room to switch to it.',
      points: [
        'The room you are hearing is always shown in the bar just '
            'above the menu at the bottom.',
        'Tap that bar to open the room, or its mic to mute.',
      ],
    ),
  ];

  final _controller = PageController();
  final _nameKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  int _page = 0;

  int get _lastPage => _steps.length; // the name page comes after the steps

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: ref.read(displayNameProvider) ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    _name.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < _lastPage) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } else {
      _finish();
    }
  }

  Future<void> _finish() async {
    if (!_nameKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    await ref.read(displayNameProvider.notifier).setName(_name.text);
    await ref.read(onboardingDoneProvider.notifier).complete();
    if (!mounted) return;

    if (widget.replay && context.canPop()) {
      context.pop();
    } else {
      context.go(Routenames.homescreen);
    }
  }

  void _skipToName() {
    _controller.animateToPage(
      _lastPage,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final onNamePage = _page == _lastPage;

    return Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(
                children: [
                  Text(
                    'How Commsly works',
                    style: AppTextStyling.labelLarge.copyWith(
                      color: context.colors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  if (!onNamePage)
                    TextButton(
                      onPressed: _skipToName,
                      child: const Text('Skip'),
                    )
                  else
                    const SizedBox(height: 48),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (page) => setState(() => _page = page),
                children: [
                  for (final step in _steps) _stepPage(step),
                  _namePage(),
                ],
              ),
            ),
            _dots(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _next,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    textStyle: AppTextStyling.labelLarge.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                    ),
                  ),
                  child: Text(
                    onNamePage
                        ? (widget.replay ? 'Done' : 'Get started')
                        : 'Next',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _illustration(IconData icon) {
    return Container(
      width: 150,
      height: 150,
      decoration: BoxDecoration(
        color: context.colors.softBlue,
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.08),
          width: 14,
        ),
      ),
      child: Center(
        child: Container(
          width: 84,
          height: 84,
          decoration: const BoxDecoration(
            gradient: AppColors.primaryGradient,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: Colors.white, size: 42),
        ),
      ),
    );
  }

  Widget _stepPage(_Step step) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 12),
      child: Column(
        children: [
          _illustration(step.icon),
          const SizedBox(height: 34),
          Text(
            step.title,
            textAlign: TextAlign.center,
            style: AppTextStyling.headlineMedium.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 24,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            step.body,
            textAlign: TextAlign.center,
            style: AppTextStyling.bodyLarge.copyWith(
              color: context.colors.textSecondary,
              height: 1.55,
            ),
          ),
          if (step.points.isNotEmpty) ...[
            const SizedBox(height: 22),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: context.colors.softBlue),
              ),
              child: Column(
                children: [
                  for (final point in step.points)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.primary,
                              size: 19,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              point,
                              style: AppTextStyling.bodyMedium.copyWith(
                                color: context.colors.textPrimary,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _namePage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 12),
      child: Form(
        key: _nameKey,
        child: Column(
          children: [
            _illustration(Icons.badge_rounded),
            const SizedBox(height: 34),
            Text(
              'What should people call you?',
              textAlign: TextAlign.center,
              style: AppTextStyling.headlineMedium.copyWith(
                color: context.colors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 24,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Your name is shown to everyone in your rooms. '
              'You can change it later in Settings.',
              textAlign: TextAlign.center,
              style: AppTextStyling.bodyLarge.copyWith(
                color: context.colors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 26),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              maxLength: DisplayNameNotifier.maxLength,
              validator: DisplayNameNotifier.validate,
              onFieldSubmitted: (_) => _finish(),
              style: AppTextStyling.bodyLarge,
              decoration: InputDecoration(
                hintText: 'Your name',
                filled: true,
                fillColor: context.colors.surface,
                prefixIcon: const Icon(Icons.person_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: context.colors.softBlue),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: context.colors.softBlue),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dots() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i <= _lastPage; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: i == _page ? 24 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == _page
                  ? AppColors.primary
                  : AppColors.primary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
      ],
    );
  }
}
