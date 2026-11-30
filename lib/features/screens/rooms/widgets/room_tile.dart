import 'package:commsly/core/network/rooms_provider.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/core/network/server/commsly_client_provider.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/core/voice/voice_room_controller.dart';
import 'package:commsly/core/widgets/create_room_modal.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const _green = Color(0xFF0AAE7A);
const _red = Color(0xFFFF4569);

// ============================================================
// ACTIONS SHARED BY EVERY SCREEN THAT SHOWS ROOMS
// ============================================================

void openRoomScreen(BuildContext context, String roomId, String roomName) {
  context.push(
    Uri(
      path: Routenames.roomDetailPath(roomId),
      queryParameters: {'name': roomName},
    ).toString(),
  );
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
  );
}

/// Lets anyone on the server create a room. You're put in it right away
/// and taken to it.
Future<void> showCreateRoomSheet(BuildContext context, WidgetRef ref) async {
  if (!ref.read(isOnServerProvider)) {
    _snack(context, 'Create or join a server first.');
    return;
  }

  String? createdName;
  String? error;

  final created = await showModalBottomSheet<bool>(
    context: context,
    // Above the whole app, so the bottom nav never covers the sheet.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: AppColors.navy.withValues(alpha: 0.5),
    builder: (_) => CreateRoomModal(
      onCreate: (name) async {
        error = await ref.read(voiceRoomProvider.notifier).createRoom(name);
        createdName = name.trim();
        return error == null;
      },
    ),
  );

  if (!context.mounted) return;
  if (created != true) {
    if (error != null) _snack(context, error!);
    return;
  }

  final roomId = ref.read(voiceRoomProvider).activeRoomId;
  if (roomId != null) {
    openRoomScreen(context, roomId, createdName ?? 'Room');
  }
}

Future<void> _joinAndOpen(
  BuildContext context,
  WidgetRef ref,
  ClientRoom room,
) async {
  final ok = await ref.read(voiceRoomProvider.notifier).joinRoom(room.id);
  if (!context.mounted) return;
  if (!ok) {
    _snack(
      context,
      ref.read(commslyClientProvider).error ?? 'Could not join the room.',
    );
    return;
  }
  openRoomScreen(context, room.id, room.name);
}

Future<void> _leave(
  BuildContext context,
  WidgetRef ref,
  ClientRoom room,
) async {
  await ref.read(voiceRoomProvider.notifier).leaveRoom(room.id);
  if (context.mounted) _snack(context, 'You left ${room.name}.');
}

Future<void> _delete(
  BuildContext context,
  WidgetRef ref,
  ClientRoom room,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text('Delete ${room.name}?'),
      content: const Text(
        'Everyone in this room will be removed. This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: TextButton.styleFrom(foregroundColor: _red),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  ref.read(commslyServerProvider).deleteRoom(room.id);
}

IconData roomIcon(String name) {
  final value = name.toLowerCase();
  if (value.contains('media') || value.contains('camera')) {
    return Icons.videocam_rounded;
  }
  if (value.contains('production') || value.contains('stage')) {
    return Icons.movie_creation_rounded;
  }
  if (value.contains('security')) return Icons.shield_outlined;
  if (value.contains('audio') || value.contains('sound')) {
    return Icons.headphones_rounded;
  }
  return Icons.record_voice_over_rounded;
}

// ============================================================
// ROOM TILE
// ============================================================

/// One room, with the one or two actions that make sense right now:
///
///  - not in it:          [Join]
///  - in it, hearing it:  [mic on/off] [Open]
///  - in it, but silent:  [Listen here] [Open]
class RoomTile extends ConsumerWidget {
  final ClientRoom room;

  const RoomTile({super.key, required this.room});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.watch(voiceRoomProvider);
    final hosting = ref.watch(
      serverControllerProvider.select((s) => s.isRunning),
    );

    final joined = room.isJoined || voice.rooms.containsKey(room.id);
    final joining = voice.isJoining(room.id);
    final active = voice.isActive(room.id);
    final micOn = voice.isTransmitting(room.id);

    final people =
        '${room.memberCount} '
        '${room.memberCount == 1 ? 'person' : 'people'}';

    final String status;
    final Color statusColor;
    if (joining) {
      status = 'Joining…';
      statusColor = context.colors.textSecondary;
    } else if (active) {
      status = micOn
          ? 'You are talking · $people'
          : 'You are listening · $people';
      statusColor = _green;
    } else if (joined) {
      status = 'Sound off · $people';
      statusColor = context.colors.textSecondary;
    } else {
      status = people;
      statusColor = context.colors.textSecondary;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: active
              ? _green.withValues(alpha: 0.45)
              : context.colors.softBlue,
          width: active ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.035),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: joined
              ? () => openRoomScreen(context, room.id, room.name)
              : () => _joinAndOpen(context, ref, room),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active
                            ? _green.withValues(alpha: 0.12)
                            : context.colors.softBlue,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        roomIcon(room.name),
                        color: active ? _green : AppColors.primary,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            room.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyling.labelLarge.copyWith(
                              color: context.colors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyling.bodySmall.copyWith(
                              color: statusColor,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (joined || hosting)
                      _menu(context, ref, joined: joined, hosting: hosting),
                  ],
                ),
                const SizedBox(height: 12),
                _actions(
                  context,
                  ref,
                  joined: joined,
                  joining: joining,
                  active: active,
                  micOn: micOn,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actions(
    BuildContext context,
    WidgetRef ref, {
    required bool joined,
    required bool joining,
    required bool active,
    required bool micOn,
  }) {
    final voice = ref.read(voiceRoomProvider.notifier);

    if (!joined || joining) {
      return SizedBox(
        width: double.infinity,
        height: 46,
        child: FilledButton.icon(
          onPressed: joining ? null : () => _joinAndOpen(context, ref, room),
          icon: const Icon(Icons.login_rounded, size: 19),
          label: Text(joining ? 'Joining…' : 'Join room'),
          style: _filled(AppColors.primary),
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 46,
            child: active
                ? FilledButton.icon(
                    onPressed: voice.toggleMute,
                    icon: Icon(
                      micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                      size: 20,
                    ),
                    label: Text(micOn ? 'Mic on' : 'Mic off'),
                    style: _filled(
                      micOn
                          ? _red
                          : (context.isDark
                                ? context.colors.border
                                : AppColors.navy),
                    ),
                  )
                : FilledButton.icon(
                    onPressed: () => voice.setActiveRoom(room.id),
                    icon: const Icon(Icons.volume_up_rounded, size: 20),
                    label: const Text('Listen here'),
                    style: _filled(AppColors.primary),
                  ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          height: 46,
          child: OutlinedButton(
            onPressed: () => openRoomScreen(context, room.id, room.name),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: BorderSide(color: context.colors.softBlue, width: 1.5),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ],
    );
  }

  Widget _menu(
    BuildContext context,
    WidgetRef ref, {
    required bool joined,
    required bool hosting,
  }) {
    return PopupMenuButton<String>(
      color: context.colors.surface,
      icon: Icon(Icons.more_vert_rounded, color: context.colors.textSecondary),
      onSelected: (value) {
        if (value == 'leave') _leave(context, ref, room);
        if (value == 'delete') _delete(context, ref, room);
      },
      itemBuilder: (_) => [
        if (joined)
          const PopupMenuItem(
            value: 'leave',
            child: Row(
              children: [
                Icon(Icons.logout_rounded, size: 19),
                SizedBox(width: 10),
                Text('Leave room'),
              ],
            ),
          ),
        if (hosting)
          const PopupMenuItem(
            value: 'delete',
            child: Row(
              children: [
                Icon(Icons.delete_outline_rounded, color: _red, size: 19),
                SizedBox(width: 10),
                Text('Delete room'),
              ],
            ),
          ),
      ],
    );
  }

  static ButtonStyle _filled(Color color) => FilledButton.styleFrom(
    backgroundColor: color,
    foregroundColor: Colors.white,
    textStyle: AppTextStyling.labelLarge.copyWith(fontWeight: FontWeight.w800),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
  );
}

// ============================================================
// CREATE ROOM BUTTON
// ============================================================

class CreateRoomButton extends ConsumerWidget {
  const CreateRoomButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton.icon(
        onPressed: () => showCreateRoomSheet(context, ref),
        icon: const Icon(Icons.add_rounded, size: 22),
        label: const Text('Create a room'),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          backgroundColor: context.colors.softBlue.withValues(alpha: 0.6),
          side: BorderSide(
            color: AppColors.primary.withValues(alpha: 0.25),
            width: 1.5,
          ),
          textStyle: AppTextStyling.labelLarge.copyWith(
            fontWeight: FontWeight.w800,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
      ),
    );
  }
}
