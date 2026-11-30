import 'package:commsly/core/network/rooms_provider.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/core/network/server/commsly_client_provider.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/core/voice/voice_room_controller.dart';
import 'package:commsly/core/widgets/commsly_header.dart';
import 'package:commsly/features/screens/rooms/widgets/room_tile.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/appText_styling.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class RoomsScreen extends ConsumerStatefulWidget {
  const RoomsScreen({super.key});

  @override
  ConsumerState<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends ConsumerState<RoomsScreen> {
  final _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!ref.read(serverControllerProvider).isRunning) {
      ref.read(commslyClientProvider.notifier).refreshRooms();
    }
  }

  @override
  Widget build(BuildContext context) {
    final onServer = ref.watch(isOnServerProvider);
    final serverName = ref.watch(currentServerNameProvider);
    final rooms = ref.watch(roomListProvider);
    final voice = ref.watch(voiceRoomProvider);

    final query = _search.toLowerCase().trim();
    final filtered = rooms
        .where((room) => room.name.toLowerCase().contains(query))
        .toList();

    bool isMine(ClientRoom room) =>
        room.isJoined || voice.rooms.containsKey(room.id);

    final mine = filtered.where(isMine).toList()
      // Active room first.
      ..sort(
        (a, b) =>
            (voice.isActive(b.id) ? 1 : 0) - (voice.isActive(a.id) ? 1 : 0),
      );
    final others = filtered.where((room) => !isMine(room)).toList();

    return Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  bottomNavInset(context),
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    const CommslyHeader(),
                    const SizedBox(height: 25),
                    _title(
                      onServer
                          ? 'Rooms on ${serverName ?? 'this server'}'
                          : 'Connect to a server to see its rooms',
                    ),
                    const SizedBox(height: 20),

                    if (!onServer)
                      _noServer(context)
                    else ...[
                      const CreateRoomButton(),
                      const SizedBox(height: 18),

                      if (rooms.length > 4) ...[
                        _searchField(),
                        const SizedBox(height: 20),
                      ],

                      if (rooms.isEmpty)
                        _emptyRooms()
                      else ...[
                        if (mine.isNotEmpty) ...[
                          _sectionTitle(
                            'Your rooms',
                            Icons.headset_mic_rounded,
                          ),
                          const SizedBox(height: 12),
                          for (final room in mine) RoomTile(room: room),
                          const SizedBox(height: 14),
                        ],
                        if (others.isNotEmpty) ...[
                          _sectionTitle(
                            mine.isEmpty ? 'Pick a room to join' : 'More rooms',
                            Icons.grid_view_rounded,
                          ),
                          const SizedBox(height: 12),
                          for (final room in others) RoomTile(room: room),
                        ],
                        if (filtered.isEmpty)
                          _smallEmpty('No rooms match your search.'),
                      ],
                    ],
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _title(String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Rooms',
          style: AppTextStyling.headlineLarge.copyWith(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          style: AppTextStyling.bodyMedium.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.colors.softBlue,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: AppColors.primary, size: 20),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: AppTextStyling.headlineMedium.copyWith(
            fontSize: 17,
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _search = value),
      style: AppTextStyling.bodyMedium,
      decoration: InputDecoration(
        hintText: 'Search rooms',
        hintStyle: AppTextStyling.bodyMedium.copyWith(
          color: context.colors.textSecondary,
        ),
        prefixIcon: Icon(
          Icons.search_rounded,
          color: context.colors.textSecondary,
        ),
        suffixIcon: _search.isNotEmpty
            ? IconButton(
                onPressed: () {
                  _searchController.clear();
                  setState(() => _search = '');
                },
                icon: const Icon(Icons.close_rounded),
              )
            : null,
        filled: true,
        fillColor: context.colors.softBlue,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
      ),
    );
  }

  Widget _noServer(BuildContext context) {
    return _card(
      icon: Icons.wifi_tethering_rounded,
      title: 'You are not on a server yet',
      body:
          'A server is one phone that everyone connects to. '
          'Start one on your phone, or join one nearby.',
      children: [
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton.icon(
            onPressed: () => context.push(Routenames.createServer),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Start a server'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: OutlinedButton.icon(
            onPressed: () => context.push(Routenames.joinServer),
            icon: const Icon(Icons.wifi_find_rounded),
            label: const Text('Join a nearby server'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: BorderSide(color: context.colors.softBlue, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyRooms() {
    return _card(
      icon: Icons.meeting_room_outlined,
      title: 'No rooms yet',
      body:
          'Rooms are talk groups, like "Camera" or "Security". '
          'Create the first one and you will be put in it.',
    );
  }

  Widget _smallEmpty(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: AppTextStyling.bodyMedium.copyWith(
          color: context.colors.textSecondary,
        ),
      ),
    );
  }

  Widget _card({
    required IconData icon,
    required String title,
    required String body,
    List<Widget> children = const [],
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.softBlue),
      ),
      child: Column(
        children: [
          Container(
            width: 74,
            height: 74,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.colors.softBlue,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(icon, size: 36, color: AppColors.primary),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTextStyling.bodyLarge.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: AppTextStyling.bodySmall.copyWith(
              color: context.colors.textSecondary,
              height: 1.5,
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
