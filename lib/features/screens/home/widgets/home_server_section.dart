import 'package:commsly/core/network/rooms_provider.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/core/voice/voice_room_controller.dart';
import 'package:commsly/features/screens/home/widgets/getting_started_card.dart';
import 'package:commsly/features/screens/rooms/widgets/room_tile.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Home while you're on a server: which server, and your rooms right
/// here so you never have to dig through tabs to talk.
class HomeServerSection extends ConsumerWidget {
  const HomeServerSection({super.key});

  static const _maxShown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hosting = ref.watch(
      serverControllerProvider.select((s) => s.isRunning),
    );
    final serverName = ref.watch(currentServerNameProvider) ?? 'Server';
    final rooms = ref.watch(roomListProvider);
    final voice = ref.watch(voiceRoomProvider);

    final mine =
        rooms.where((r) => r.isJoined || voice.rooms.containsKey(r.id)).toList()
          ..sort(
            (a, b) =>
                (voice.isActive(b.id) ? 1 : 0) - (voice.isActive(a.id) ? 1 : 0),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _serverCard(context, serverName, hosting: hosting),
        const SizedBox(height: 20),
        const GettingStartedCard(),
        Row(
          children: [
            Expanded(
              child: Text(
                'Your rooms',
                style: AppTextStyling.headlineMedium.copyWith(
                  color: context.colors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 19,
                ),
              ),
            ),
            if (rooms.isNotEmpty)
              TextButton(
                onPressed: () => context.go(Routenames.rooms),
                child: Text('All rooms (${rooms.length})'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (mine.isEmpty)
          _pickRoomPrompt(context, hasRooms: rooms.isNotEmpty)
        else ...[
          for (final room in mine.take(_maxShown)) RoomTile(room: room),
          if (mine.length > _maxShown)
            Center(
              child: TextButton(
                onPressed: () => context.go(Routenames.rooms),
                child: Text('+${mine.length - _maxShown} more of your rooms'),
              ),
            ),
        ],
        const SizedBox(height: 6),
        const CreateRoomButton(),
      ],
    );
  }

  Widget _serverCard(
    BuildContext context,
    String serverName, {
    required bool hosting,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.go(Routenames.serverDashboard),
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  hosting ? Icons.cell_tower_rounded : Icons.wifi_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hosting ? 'You are hosting' : 'You are connected to',
                      style: AppTextStyling.bodySmall.copyWith(
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      serverName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyling.labelLarge.copyWith(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'Manage',
                style: AppTextStyling.labelMedium.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pickRoomPrompt(BuildContext context, {required bool hasRooms}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.softBlue),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.record_voice_over_rounded,
            color: AppColors.primary,
            size: 40,
          ),
          const SizedBox(height: 12),
          Text(
            hasRooms ? 'Join a room to start talking' : 'No rooms yet',
            style: AppTextStyling.bodyLarge.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasRooms
                ? 'Rooms are talk groups. Pick one and everyone in it '
                      'can hear each other.'
                : 'Create the first room below. You will be put in it '
                      'straight away.',
            textAlign: TextAlign.center,
            style: AppTextStyling.bodySmall.copyWith(
              color: context.colors.textSecondary,
              height: 1.5,
            ),
          ),
          if (hasRooms) ...[
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => context.go(Routenames.rooms),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: const Text('See rooms'),
            ),
          ],
        ],
      ),
    );
  }
}
