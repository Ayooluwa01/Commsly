import 'package:commsly/core/network/server/commsly_client_provider.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:commsly/core/voice/voice_room_controller.dart';
import 'package:commsly/features/providers/display_name_provider.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/themes/appText_styling.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Member presence model for this screen, built from the voice session.
class RoomMember {
  final String id;
  final String name;
  final bool isSpeaking;
  final bool isMuted;
  final bool isHost;
  final bool isConnecting;

  /// Member has another room's audio active, so they can't hear this one.
  final bool isAway;

  /// Name used for the avatar initials (your own tile is labelled "You").
  final String? avatarName;

  const RoomMember({
    required this.id,
    required this.name,
    this.isSpeaking = false,
    this.isMuted = false,
    this.isHost = false,
    this.isConnecting = false,
    this.isAway = false,
    this.avatarName,
  });
}

class RoomDetailScreen extends ConsumerStatefulWidget {
  final String roomId;
  final String roomName;

  const RoomDetailScreen({
    super.key,
    required this.roomId,
    required this.roomName,
  });

  @override
  ConsumerState<RoomDetailScreen> createState() => _RoomDetailScreenState();
}

class _RoomDetailScreenState extends ConsumerState<RoomDetailScreen> {
  bool _leaving = false;
  bool _joining = false;

  // Mic is on when joined and not muted (Meet-style toggle).
  bool _micEnabled = false;

  static const Color _green = Color(0xFF12BA82);
  static const Color _red = Color(0xFFFF4569);

  @override
  Widget build(BuildContext context) {
    ref.listen(voiceRoomProvider.select((voice) => voice.error), (_, error) {
      if (error == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), behavior: SnackBarBehavior.floating),
      );
      ref.read(voiceRoomProvider.notifier).clearError();
    });

    final hosting = ref.watch(serverControllerProvider).isRunning;
    final client = ref.watch(commslyClientProvider);
    final voice = ref.watch(voiceRoomProvider);

    final session = voice.session(widget.roomId);
    final isJoined = voice.isInRoom(widget.roomId);
    final isActive = voice.isActive(widget.roomId);
    final isConnecting = _joining || voice.isJoining(widget.roomId);
    final participants = session?.participants ?? const <VoiceParticipant>[];

    _micEnabled = voice.isTransmitting(widget.roomId);

    // Outside the room, fall back to the server's member count.
    final int memberCount;
    if (isJoined) {
      memberCount = participants.length + 1;
    } else if (hosting) {
      memberCount =
          ref
              .read(commslyServerProvider)
              .rooms
              .where((r) => r.id == widget.roomId)
              .firstOrNull
              ?.memberCount ??
          0;
    } else {
      memberCount =
          client.rooms
              .where((r) => r.id == widget.roomId)
              .firstOrNull
              ?.memberCount ??
          0;
    }

    final members = <RoomMember>[
      RoomMember(
        id: session?.selfId ?? 'local-user',
        name: 'You',
        avatarName: ref.watch(displayNameProvider),
        isSpeaking: _micEnabled && voice.localSpeaking,
        isMuted: !_micEnabled,
        isHost: hosting,
        isAway: isJoined && !isActive,
      ),
      if (isJoined)
        ...participants.map(
          (p) => RoomMember(
            id: p.peerId,
            name: p.name,
            isSpeaking: p.speaking,
            isMuted: p.muted,
            isHost: p.isHost,
            isConnecting: p.isConnecting,
            isAway: !p.listening,
          ),
        ),
    ];

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: _appBar(context, memberCount),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _roomBanner(memberCount: memberCount, isJoined: isJoined),

                    const SizedBox(height: 27),

                    _sectionHeader(
                      'Members ($memberCount)',
                      Icons.groups_rounded,
                    ),

                    const SizedBox(height: 16),

                    _membersGrid(members, isJoined: isJoined),

                    const SizedBox(height: 30),

                    _microphoneSection(
                      isJoined,
                      micAvailable: voice.micAvailable,
                      isActive: isActive,
                    ),

                    const SizedBox(height: 22),

                    _microphoneInfo(),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            _bottomAction(isJoined: isJoined, isConnecting: isConnecting),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // APP BAR
  // ============================================================

  PreferredSizeWidget _appBar(BuildContext context, int memberCount) {
    return AppBar(
      backgroundColor: context.colors.background,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 78,
      leading: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: Icon(
          Icons.arrow_back_ios_new_rounded,
          color: context.colors.textPrimary,
          size: 20,
        ),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          Container(
            height: 52,
            width: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.colors.softBlue,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              _roomIcon(widget.roomName),
              color: AppColors.primary,
              size: 27,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyling.labelLarge.copyWith(
                    fontSize: 17,
                    color: context.colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Container(
                      height: 7,
                      width: 7,
                      decoration: const BoxDecoration(
                        // color: _green,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        '$memberCount active',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyling.bodySmall.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        PopupMenuButton<String>(
          color: context.colors.surface,
          icon: Icon(
            Icons.more_vert_rounded,
            color: context.colors.textPrimary,
          ),
          onSelected: (value) {
            if (value == 'leave') {
              _confirmLeaveRoom();
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'leave',
              child: Row(
                children: [
                  Icon(Icons.logout_rounded, color: _red, size: 19),
                  SizedBox(width: 10),
                  Text('Leave Room'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  // ============================================================
  // ROOM BANNER
  // ============================================================

  Widget _roomBanner({required int memberCount, required bool isJoined}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        color: context.colors.softBlue,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(17),
            ),
            child: Icon(
              _roomIcon(widget.roomName),
              size: 28,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyling.labelLarge.copyWith(
                    fontSize: 16,
                    color: context.colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Team communication room',
                  style: AppTextStyling.bodySmall.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              // color: isJoined
              //     ? const Color(0xFFDEF8EE)
              //     : const Color(0xFFE8EDF5),
              borderRadius: BorderRadius.circular(25),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 7,
                  width: 7,
                  decoration: BoxDecoration(
                    // color: isJoined ? _green : Colors.grey,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  isJoined ? 'Joined' : 'Left',
                  style: AppTextStyling.labelMedium.copyWith(
                    // color: isJoined
                    //     ? const Color(0xFF0A986A)
                    //     : context.colors.textSecondary,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // MEMBERS
  // ============================================================

  Widget _sectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.colors.softBlue,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: AppColors.primary, size: 22),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: AppTextStyling.headlineMedium.copyWith(
            fontSize: 18,
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _membersGrid(List<RoomMember> members, {required bool isJoined}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      decoration: _cardDecoration(),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              const columns = 3;
              const spacing = 9.0;
              final width =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: 24,
                children: members
                    .map(
                      (member) =>
                          SizedBox(width: width, child: _memberTile(member)),
                    )
                    .toList(),
              );
            },
          ),
          if (members.length == 1) ...[
            const SizedBox(height: 23),
            Text(
              isJoined
                  ? 'No one else is here yet. Members appear as they join.'
                  : 'Join the room to see who is here and start talking.',
              textAlign: TextAlign.center,
              style: AppTextStyling.bodySmall.copyWith(
                color: context.colors.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _memberTile(RoomMember member) {
    final speaking = member.isSpeaking;
    final color = speaking ? AppColors.primary : context.colors.textSecondary;

    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: EdgeInsets.all(speaking ? 5 : 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: speaking ? AppColors.primary : context.colors.softBlue,
                  width: speaking ? 3 : 2,
                ),
                boxShadow: speaking
                    ? [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.2),
                          blurRadius: 17,
                        ),
                      ]
                    : [],
              ),
              child: CircleAvatar(
                radius: 33,
                backgroundColor: context.colors.softBlue,
                child: Text(
                  _initials(member.avatarName ?? member.name),
                  style: AppTextStyling.headlineMedium.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            Positioned(
              right: -2,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: speaking
                      ? AppColors.primary
                      : context.colors.textSecondary,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.colors.surface, width: 2),
                ),
                child: Icon(
                  member.isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color: Colors.white,
                  size: 14,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                member.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyling.labelMedium.copyWith(
                  color: context.colors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
            if (member.isHost) ...[
              const SizedBox(width: 3),
              const Icon(
                Icons.workspace_premium_rounded,
                color: AppColors.primary,
                size: 15,
              ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              height: 7,
              width: 7,
              decoration: BoxDecoration(
                color: speaking
                    ? _green
                    : context.colors.textSecondary.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                member.isConnecting
                    ? 'Connecting…'
                    : speaking
                    ? 'Speaking'
                    : member.isAway
                    ? 'In another room'
                    : member.isMuted
                    ? 'Muted'
                    : 'Listening',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyling.bodySmall.copyWith(
                  color: speaking ? color : context.colors.textSecondary,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ============================================================
  // MICROPHONE
  // ============================================================

  Widget _microphoneSection(
    bool isJoined, {
    required bool micAvailable,
    required bool isActive,
  }) {
    final roomAudioMuted = !isActive;

    return Column(
      children: [
        Center(
          child: GestureDetector(
            onTap: isJoined ? () => _onMicTap(isActive) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 230),
              width: 190,
              height: 190,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _micEnabled
                    ? _red.withValues(alpha: 0.08)
                    : context.colors.softBlue.withValues(alpha: 0.7),
                shape: BoxShape.circle,
                border: Border.all(
                  color: _micEnabled
                      ? _red.withValues(alpha: 0.20)
                      : AppColors.primary.withValues(alpha: 0.10),
                  width: 5,
                ),
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: _micEnabled
                      ? const LinearGradient(
                          colors: [Color(0xFFFF6684), Color(0xFFFF3158)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : AppColors.primaryGradient,
                  boxShadow: [
                    BoxShadow(
                      color: (_micEnabled ? _red : AppColors.primary)
                          .withValues(alpha: 0.24),
                      blurRadius: 25,
                      offset: const Offset(0, 9),
                    ),
                  ],
                ),
                child: Icon(
                  _micEnabled ? Icons.mic_rounded : Icons.mic_none_rounded,
                  color: Colors.white,
                  size: 78,
                ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 18),

        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(
            !isJoined
                ? 'You are not in this room'
                : !isActive
                ? 'Room audio is off'
                : !micAvailable
                ? 'Listening only'
                : _micEnabled
                ? 'You are unmuted'
                : 'You are muted',
            key: ValueKey('$_micEnabled-$isJoined-$isActive'),
            textAlign: TextAlign.center,
            style: AppTextStyling.headlineMedium.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 19,
            ),
          ),
        ),

        const SizedBox(height: 8),

        Text(
          !isJoined
              ? 'Join the room to talk with everyone in it'
              : !isActive
              ? 'Tap the mic to switch to this room and talk. '
                    'Your other rooms will go silent.'
              : !micAvailable
              ? 'Allow microphone access in Settings to speak'
              : _micEnabled
              ? 'Everyone in the room can hear you. Tap to mute.'
              : 'Tap to unmute. No need to hold the button.',
          textAlign: TextAlign.center,
          style: AppTextStyling.bodyMedium.copyWith(
            color: context.colors.textSecondary,
          ),
        ),

        const SizedBox(height: 16),

        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _statusChip(
              icon: _micEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
              label: _micEnabled ? 'Mic On' : 'Mic Off',
              active: _micEnabled,
              activeColor: _red,
              onTap: isJoined ? () => _onMicTap(isActive) : null,
            ),
            const SizedBox(width: 10),
            _statusChip(
              icon: roomAudioMuted
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
              label: roomAudioMuted ? 'Room Audio Off' : 'Room Audio On',
              active: roomAudioMuted,
              activeColor: AppColors.warning,
              onTap: isJoined
                  ? () => ref
                        .read(voiceRoomProvider.notifier)
                        .toggleRoomAudio(widget.roomId)
                  : null,
            ),
          ],
        ),
      ],
    );
  }

  Widget _statusChip({
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    VoidCallback? onTap,
  }) {
    final color = active ? activeColor : AppColors.primary;

    return Material(
      color: active
          ? activeColor.withValues(alpha: 0.1)
          : context.colors.softBlue,
      borderRadius: BorderRadius.circular(25),
      child: InkWell(
        borderRadius: BorderRadius.circular(25),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 17),
              const SizedBox(width: 7),
              Text(
                label,
                style: AppTextStyling.labelMedium.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _microphoneInfo() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: context.colors.softBlue,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: AppColors.primary,
            size: 23,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Everyone in this room can speak at the same time. '
              'You can be in several rooms, but only one room\'s audio '
              'is on at a time. Turning it on here silences the others.',
              style: AppTextStyling.bodySmall.copyWith(
                color: context.colors.textPrimary,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // LEAVE ROOM
  // ============================================================

  Widget _bottomAction({required bool isJoined, required bool isConnecting}) {
    if (!isJoined) {
      return Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        color: context.colors.background,
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton.icon(
            onPressed: isConnecting ? null : _joinRoom,
            icon: isConnecting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.call_rounded),
            label: Text(isConnecting ? 'Joining...' : 'Join Room'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              textStyle: AppTextStyling.labelLarge.copyWith(
                fontWeight: FontWeight.w800,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: BoxDecoration(
        color: context.colors.background,
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.035),
            blurRadius: 15,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SizedBox(
        width: double.infinity,
        height: 54,
        child: OutlinedButton.icon(
          onPressed: _leaving || !isJoined ? null : _confirmLeaveRoom,
          icon: _leaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.logout_rounded),
          label: Text(_leaving ? 'Leaving...' : 'Leave Room'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _red,
            side: const BorderSide(color: _red),
            backgroundColor: _red.withValues(alpha: 0.035),
            textStyle: AppTextStyling.labelLarge.copyWith(
              fontWeight: FontWeight.w800,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLeaveRoom() async {
    if (_leaving) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Leave this room?'),
        content: Text(
          'You will leave ${widget.roomName} and stop '
          'participating in its communication.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: _red),
            child: const Text('Leave Room'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _leaving = true);

    final success = await ref
        .read(voiceRoomProvider.notifier)
        .leaveRoom(widget.roomId);

    if (!mounted) return;

    setState(() => _leaving = false);

    if (success) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Unable to leave room.')));
    }
  }

  /// In the active room the mic toggles mute. In a silent room it
  /// switches this room on and unmutes, since tapping the mic means you
  /// want to talk here.
  void _onMicTap(bool isActive) {
    final voice = ref.read(voiceRoomProvider.notifier);
    if (isActive) {
      voice.toggleMute();
    } else {
      voice.setActiveRoom(widget.roomId, unmute: true);
    }
  }

  Future<void> _joinRoom() async {
    setState(() => _joining = true);
    final ok = await ref
        .read(voiceRoomProvider.notifier)
        .joinRoom(widget.roomId);
    if (!mounted) return;
    setState(() => _joining = false);
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Unable to join room.')));
    }
  }

  // ============================================================
  // HELPERS
  // ============================================================

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));

    if (parts.isEmpty || parts.first.isEmpty) return '?';

    if (parts.length == 1) {
      return parts.first[0].toUpperCase();
    }

    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  IconData _roomIcon(String name) {
    final value = name.toLowerCase();

    if (value.contains('camera') || value.contains('media')) {
      return Icons.videocam_rounded;
    }
    if (value.contains('production') || value.contains('stage')) {
      return Icons.movie_creation_rounded;
    }
    if (value.contains('security')) {
      return Icons.shield_outlined;
    }
    if (value.contains('audio') || value.contains('sound')) {
      return Icons.headphones_rounded;
    }

    return Icons.record_voice_over_rounded;
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: context.colors.softBlue),
      boxShadow: [
        BoxShadow(
          color: AppColors.navy.withValues(alpha: 0.035),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }
}
