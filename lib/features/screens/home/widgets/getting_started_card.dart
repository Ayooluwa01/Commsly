import 'package:commsly/core/network/rooms_provider.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/core/voice/voice_room_controller.dart';
import 'package:commsly/features/screens/rooms/widgets/room_tile.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The four steps to a working voice room, ticked off as they really
/// happen, with the next step highlighted and a button for it.
class GettingStartedCard extends ConsumerWidget {
  const GettingStartedCard({super.key});

  static const _green = Color(0xFF12BA82);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hosting = ref.watch(
      serverControllerProvider.select((s) => s.isRunning),
    );
    final onServer = ref.watch(isOnServerProvider);
    final serverName = ref.watch(currentServerNameProvider);
    final rooms = ref.watch(roomListProvider);
    final voice = ref.watch(voiceRoomProvider);
    final hostMembers = hosting ? ref.watch(hostMemberCountProvider) : 0;

    final mySessions = voice.rooms.values.toList();
    final talkingWithOthers = mySessions.any((s) => s.participants.isNotEmpty);

    final done = [
      onServer,
      hosting ? hostMembers > 0 : onServer,
      rooms.isNotEmpty,
      talkingWithOthers,
    ];
    final current = done.indexOf(false); // -1 when everything is done

    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.flag_rounded,
                color: AppColors.primary,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  current == -1 ? 'You are all set!' : 'Getting started',
                  style: AppTextStyling.headlineMedium.copyWith(
                    color: context.colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
              Text(
                '${done.where((d) => d).length}/4',
                style: AppTextStyling.labelMedium.copyWith(
                  color: context.colors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _step(
            context,
            ref,
            number: 1,
            title: 'Create a server',
            detail: done[0]
                ? (hosting
                      ? 'You are hosting ${serverName ?? 'a server'}.'
                      : 'Someone created ${serverName ?? 'the server'}.')
                : 'One person taps "Start a server" above. Their phone '
                      'becomes the hub for everyone.',
            isDone: done[0],
            isCurrent: current == 0,
          ),
          _step(
            context,
            ref,
            number: 2,
            title: 'Others join the server',
            detail: done[1]
                ? (hosting
                      ? '$hostMembers ${hostMembers == 1 ? 'person has' : 'people have'} joined.'
                      : 'You joined ${serverName ?? 'the server'}.')
                : 'Everyone else connects to the same Wi-Fi or hotspot, '
                      'taps "Join a server" and picks '
                      '${serverName == null ? 'it' : '"$serverName"'}.',
            isDone: done[1],
            isCurrent: current == 1,
          ),
          _step(
            context,
            ref,
            number: 3,
            title: 'Someone creates a room',
            detail: done[2]
                ? '${rooms.length} ${rooms.length == 1 ? 'room is' : 'rooms are'} ready.'
                : 'Anyone on the server can create a room, like '
                      '"Camera" or "Security".',
            isDone: done[2],
            isCurrent: current == 2,
            action: current == 2
                ? _actionButton(
                    'Create a room',
                    Icons.add_rounded,
                    () => showCreateRoomSheet(context, ref),
                  )
                : null,
          ),
          _step(
            context,
            ref,
            number: 4,
            title: 'Others join the room',
            detail: done[3]
                ? 'You are talking with your team. Tap the mic to speak.'
                : mySessions.isEmpty
                ? 'Everyone taps "Join room" on the same room. Then '
                      'tap the mic to talk.'
                : 'You are in the room. Waiting for others to tap '
                      '"Join room".',
            isDone: done[3],
            isCurrent: current == 3,
            isLast: true,
            action: current == 3 && mySessions.isEmpty
                ? _actionButton(
                    'See rooms',
                    Icons.meeting_room_outlined,
                    () => context.go(Routenames.rooms),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _step(
    BuildContext context,
    WidgetRef ref, {
    required int number,
    required String title,
    required String detail,
    required bool isDone,
    required bool isCurrent,
    bool isLast = false,
    Widget? action,
  }) {
    final circleColor = isDone
        ? _green
        : isCurrent
        ? AppColors.primary
        : context.colors.softBlue;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Number / tick, with a line down to the next step.
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: circleColor,
                    shape: BoxShape.circle,
                  ),
                  child: isDone
                      ? const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 18,
                        )
                      : Text(
                          '$number',
                          style: AppTextStyling.labelMedium.copyWith(
                            color: isCurrent
                                ? Colors.white
                                : context.colors.textSecondary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: isDone
                          ? _green.withValues(alpha: 0.4)
                          : context.colors.softBlue,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                top: 4,
                right: 8,
                bottom: isLast ? 0 : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyling.labelLarge.copyWith(
                      color: isDone || isCurrent
                          ? context.colors.textPrimary
                          : context.colors.textSecondary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    style: AppTextStyling.bodySmall.copyWith(
                      color: isDone ? _green : context.colors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  if (action != null) ...[const SizedBox(height: 10), action],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton(String label, IconData icon, VoidCallback onTap) {
    return SizedBox(
      height: 42,
      child: FilledButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 19),
        label: Text(label),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          textStyle: AppTextStyling.labelLarge.copyWith(
            fontWeight: FontWeight.w800,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
      ),
    );
  }
}
