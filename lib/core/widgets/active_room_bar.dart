import 'package:commsly/core/voice/voice_room_controller.dart';
import 'package:commsly/features/screens/rooms/widgets/room_tile.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shown above the bottom nav on every tab while a room's audio is on:
/// which room you hear, a one-tap mic toggle, and a tap to open the room.
class ActiveRoomBar extends ConsumerWidget {
  const ActiveRoomBar({super.key});

  static const _green = Color(0xFF12BA82);
  static const _red = Color(0xFFFF4569);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.watch(voiceRoomProvider);
    final roomId = voice.activeRoomId;
    final session = roomId == null ? null : voice.session(roomId);

    if (roomId == null || session == null || !voice.isInRoom(roomId)) {
      return const SizedBox.shrink();
    }

    final name = session.roomName ?? 'Room';
    final micOn = voice.isTransmitting(roomId);
    final others = session.participants.length;
    final speaker = session.participants
        .where((p) => p.speaking)
        .map((p) => p.name)
        .firstOrNull;

    final subtitle = speaker != null
        ? '$speaker is talking'
        : micOn
        ? 'Everyone here can hear you'
        : others == 0
        ? 'Waiting for others to join'
        : '$others other${others == 1 ? '' : 's'} here · you are muted';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: context.isDark ? context.colors.softBlue : AppColors.navy,
        borderRadius: BorderRadius.circular(20),
        elevation: 6,
        shadowColor: AppColors.navy.withValues(alpha: 0.3),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => openRoomScreen(context, roomId, name),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: speaker != null || voice.localSpeaking
                        ? _green
                        : _green.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyling.labelLarge.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyling.bodySmall.copyWith(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: micOn ? 'Mute microphone' : 'Unmute microphone',
                  child: Material(
                    color: micOn ? _red : Colors.white.withValues(alpha: 0.14),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () =>
                          ref.read(voiceRoomProvider.notifier).toggleMute(),
                      child: SizedBox(
                        width: 46,
                        height: 46,
                        child: Icon(
                          micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                          color: Colors.white,
                          size: 23,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
