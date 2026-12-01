import 'dart:async';

import 'package:commsly/core/network/server/commsly_client_provider.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:commsly/core/voice/voice_background_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

// ============================================================
// MODELS
// ============================================================

enum VoiceStatus { joining, connected }

class VoiceParticipant {
  final String peerId;
  final String name;
  final bool isHost;
  final bool muted;

  /// False when this member has another room active (they can't hear you).
  final bool listening;
  final bool speaking;
  final RTCPeerConnectionState? connection;

  const VoiceParticipant({
    required this.peerId,
    required this.name,
    this.isHost = false,
    this.muted = true,
    this.listening = false,
    this.speaking = false,
    this.connection,
  });

  factory VoiceParticipant.fromJson(Map<String, dynamic> json) {
    return VoiceParticipant(
      peerId: json['peerId']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Member',
      isHost: json['isHost'] == true,
      muted: json['muted'] != false,
      listening: json['listening'] == true,
    );
  }

  bool get isConnecting =>
      connection == null ||
      connection == RTCPeerConnectionState.RTCPeerConnectionStateNew ||
      connection == RTCPeerConnectionState.RTCPeerConnectionStateConnecting;

  VoiceParticipant copyWith({
    bool? muted,
    bool? listening,
    bool? speaking,
    RTCPeerConnectionState? connection,
  }) {
    return VoiceParticipant(
      peerId: peerId,
      name: name,
      isHost: isHost,
      muted: muted ?? this.muted,
      listening: listening ?? this.listening,
      speaking: speaking ?? this.speaking,
      connection: connection ?? this.connection,
    );
  }
}

/// One room the user is a member of.
class VoiceRoomSession {
  final String roomId;
  final String? roomName;
  final String? selfId;
  final VoiceStatus status;
  final List<VoiceParticipant> participants;

  const VoiceRoomSession({
    required this.roomId,
    this.roomName,
    this.selfId,
    this.status = VoiceStatus.joining,
    this.participants = const [],
  });

  VoiceRoomSession copyWith({
    String? roomName,
    String? selfId,
    VoiceStatus? status,
    List<VoiceParticipant>? participants,
  }) {
    return VoiceRoomSession(
      roomId: roomId,
      roomName: roomName ?? this.roomName,
      selfId: selfId ?? this.selfId,
      status: status ?? this.status,
      participants: participants ?? this.participants,
    );
  }
}

class VoiceRoomState {
  /// Every room the user has joined, by room id.
  final Map<String, VoiceRoomSession> rooms;

  /// The one room whose audio is on: you hear it, and your mic (when
  /// unmuted) goes to it. Every other joined room is silent both ways.
  final String? activeRoomId;

  /// Mic is captured for the whole session; muting only stops sending.
  final bool localMuted;
  final bool localSpeaking;

  /// False when microphone access was denied: the user can still listen.
  final bool micAvailable;
  final String? error;

  const VoiceRoomState({
    this.rooms = const {},
    this.activeRoomId,
    this.localMuted = true,
    this.localSpeaking = false,
    this.micAvailable = true,
    this.error,
  });

  VoiceRoomSession? session(String roomId) => rooms[roomId];

  bool isInRoom(String roomId) =>
      rooms[roomId]?.status == VoiceStatus.connected;

  bool isJoining(String roomId) => rooms[roomId]?.status == VoiceStatus.joining;

  bool isActive(String roomId) => activeRoomId == roomId && isInRoom(roomId);

  /// Your mic reaches this room right now.
  bool isTransmitting(String roomId) =>
      isActive(roomId) && !localMuted && micAvailable;

  VoiceRoomState copyWith({
    Map<String, VoiceRoomSession>? rooms,
    String? activeRoomId,
    bool clearActiveRoom = false,
    bool? localMuted,
    bool? localSpeaking,
    bool? micAvailable,
    String? error,
    bool clearError = false,
  }) {
    return VoiceRoomState(
      rooms: rooms ?? this.rooms,
      activeRoomId: clearActiveRoom
          ? null
          : (activeRoomId ?? this.activeRoomId),
      localMuted: localMuted ?? this.localMuted,
      localSpeaking: localSpeaking ?? this.localSpeaking,
      micAvailable: micAvailable ?? this.micAvailable,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

// ============================================================
// PROVIDER
// ============================================================

final voiceRoomProvider = NotifierProvider<VoiceRoomController, VoiceRoomState>(
  VoiceRoomController.new,
);

enum _Transport { host, client }

class _PeerLink {
  final RTCPeerConnection pc;
  RTCRtpSender? sender;
  bool remoteDescriptionSet = false;
  bool? transmitting;
  final List<RTCIceCandidate> pendingCandidates = [];
  final List<MediaStreamTrack> remoteAudio = [];

  // Previous playout counters, to report concealment per interval.
  num lastConcealed = 0;
  num lastSamples = 0;

  _PeerLink(this.pc);
}

// ============================================================
// CONTROLLER
// ============================================================

/// Runs WebRTC audio for every room the user is in.
///
/// Each room is its own full mesh of peer connections, so a voice only
/// ever reaches people in that room. Only the active room is audible and
/// receives your mic; the others stay connected but silent both ways.
///
/// Signaling goes through the Commsly server (WebSocket for clients,
/// in-process for the host). The newest member of a room sends offers to
/// everyone already there, so two peers never offer to each other at once.
class VoiceRoomController extends Notifier<VoiceRoomState> {
  /// Voice diagnostics in the system log (`adb logcat | grep Voice`).
  /// debugPrint is used because dart:developer logs don't reach logcat in
  /// release builds. Turn off once voice is verified on real devices.
  static const _diagnostics = true;

  static void _log(String message) {
    if (_diagnostics) debugPrint('[Voice] $message');
  }

  Timer? _diagTimer;

  static const _rtcConfig = <String, dynamic>{
    // Local network only: host ICE candidates are enough.
    'iceServers': <dynamic>[],
    'sdpSemantics': 'unified-plan',
  };

  static const _speakingThreshold = 0.03;

  final List<StreamSubscription<Map<String, dynamic>>> _subs = [];

  /// roomId -> peerId -> connection.
  final Map<String, Map<String, _PeerLink>> _links = {};

  MediaStream? _localStream;
  _Transport? _transport;
  Timer? _levelTimer;

  // Events are processed one at a time so an ICE candidate never
  // races ahead of the offer it belongs to.
  Future<void> _queue = Future.value();

  /// Waiting for the server to confirm a room we asked it to create.
  Completer<String?>? _pendingCreate;

  /// Rooms that should become the active room once the join completes.
  final Set<String> _activateOnJoin = {};

  @override
  VoiceRoomState build() {
    final client = ref.read(commslyClientProvider.notifier);
    final server = ref.read(commslyServerProvider);

    _subs
      ..add(client.voiceEvents.listen((e) => _enqueue(e, _Transport.client)))
      ..add(server.hostEvents.listen((e) => _enqueue(e, _Transport.host)));

    ref.onDispose(() {
      for (final sub in _subs) {
        sub.cancel();
      }
      _subs.clear();
      unawaited(_closeAll());
    });

    return const VoiceRoomState();
  }

  MediaStreamTrack? get _micTrack => _localStream?.getAudioTracks().firstOrNull;

  // ==========================================================
  // PUBLIC API
  // ==========================================================

  /// Captures the microphone (first room only), then asks the server to
  /// join [roomId]. The first room joined becomes the active one; with
  /// [activate] it becomes active even if another room already is.
  Future<bool> joinRoom(String roomId, {bool activate = true}) async {
    if (state.rooms.containsKey(roomId)) {
      if (activate && state.isInRoom(roomId)) await setActiveRoom(roomId);
      return true;
    }
    if (activate) _activateOnJoin.add(roomId);

    _transport ??= ref.read(serverControllerProvider).isRunning
        ? _Transport.host
        : _Transport.client;

    _putSession(VoiceRoomSession(roomId: roomId));

    final micOk = await _ensureMicrophone();
    state = state.copyWith(micAvailable: micOk);

    final sent = _transport == _Transport.host
        ? ref.read(commslyServerProvider).hostJoinRoom(roomId)
        : ref.read(commslyClientProvider.notifier).joinRoom(roomId);

    if (!sent) {
      await _closeRoom(roomId);
      state = state.copyWith(error: 'Unable to join room.');
    }

    return sent;
  }

  /// Creates a room on the current server and joins it straight away.
  /// The new room becomes the active one. Returns an error message, or
  /// null on success.
  Future<String?> createRoom(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Enter a room name.';
    if (_pendingCreate != null) return 'Already creating a room.';

    _transport ??= ref.read(serverControllerProvider).isRunning
        ? _Transport.host
        : _Transport.client;

    final micOk = await _ensureMicrophone();
    state = state.copyWith(micAvailable: micOk);

    final completer = _pendingCreate = Completer<String?>();
    _send({'type': 'room:create', 'name': trimmed});

    final String? roomId;
    try {
      roomId = await completer.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      return 'The server did not respond. Try again.';
    } finally {
      _pendingCreate = null;
    }

    if (roomId == null) {
      if (state.rooms.isEmpty) await _closeAll();
      return 'A room with that name already exists.';
    }

    // Creating a room means you want to be in it.
    await setActiveRoom(roomId);
    return null;
  }

  Future<bool> leaveRoom(String roomId) async {
    final hosting =
        _transport == _Transport.host ||
        ref.read(serverControllerProvider).isRunning;

    final ok = hosting
        ? ref.read(commslyServerProvider).hostLeaveRoom(roomId)
        : ref.read(commslyClientProvider.notifier).leaveRoom(roomId);

    await _closeRoom(roomId);
    return ok;
  }

  /// Makes [roomId] the one room you hear and talk in; every other room
  /// goes silent. Pass null to turn room audio off everywhere.
  /// Switching rooms mutes your mic so you never talk into a room by
  /// accident.
  Future<void> setActiveRoom(String? roomId, {bool unmute = false}) async {
    if (roomId != null && !state.isInRoom(roomId)) return;

    final previous = state.activeRoomId;
    final switching = previous != roomId;

    if (!unmute || !state.micAvailable) {
      if (switching) _applyLocalMute(true);
    } else {
      _applyLocalMute(false);
    }

    state = state.copyWith(
      activeRoomId: roomId,
      clearActiveRoom: roomId == null,
      localMuted: unmute && state.micAvailable
          ? false
          : (switching ? true : state.localMuted),
      localSpeaking: false,
      clearError: true,
    );

    await _applyRouting();
    if (previous != null) _reportVoiceState(previous);
    if (roomId != null && roomId != previous) _reportVoiceState(roomId);
    _updateBackgroundService();
  }

  /// Turns a room's audio on (making it the active room) or off.
  Future<void> toggleRoomAudio(String roomId) =>
      setActiveRoom(state.activeRoomId == roomId ? null : roomId);

  Future<void> toggleMute() => setMuted(!state.localMuted);

  /// Mutes or unmutes your mic in the active room.
  Future<void> setMuted(bool muted) async {
    final roomId = state.activeRoomId;
    if (roomId == null || !state.isInRoom(roomId)) return;

    if (!muted && !state.micAvailable) {
      state = state.copyWith(
        error: 'Microphone access is off. Enable it in Settings to speak.',
      );
      return;
    }

    _applyLocalMute(muted);
    state = state.copyWith(
      localMuted: muted,
      localSpeaking: muted ? false : state.localSpeaking,
      clearError: true,
    );

    await _applyRouting();
    _reportVoiceState(roomId);
    _updateBackgroundService();
  }

  void clearError() => state = state.copyWith(clearError: true);

  // ==========================================================
  // EVENTS
  // ==========================================================

  void _enqueue(Map<String, dynamic> event, _Transport from) {
    _queue = _queue.then((_) => _handleEvent(event, from)).catchError((
      Object error,
      StackTrace stack,
    ) {
      _log('Event ${event['type']} failed: $error\n$stack');
    });
  }

  Future<void> _handleEvent(Map<String, dynamic> e, _Transport from) async {
    final type = e['type'];

    if (type == 'voice:reset') {
      if (_transport == from) await _closeAll();
      return;
    }

    if (type == 'room:joined') {
      _transport ??= from;
      if (_transport == from) {
        await _onRoomJoined(e);
        final pending = _pendingCreate;
        if (pending != null && !pending.isCompleted) {
          pending.complete(e['roomId']?.toString());
        }
      }
      return;
    }

    if (type == 'room:error') {
      final pending = _pendingCreate;
      if (_transport == from && pending != null && !pending.isCompleted) {
        pending.complete(null);
      }
      return;
    }

    final roomId = e['roomId']?.toString();
    if (_transport != from || roomId == null) return;
    if (!state.rooms.containsKey(roomId)) return;

    switch (type) {
      case 'room:left':
        await _closeRoom(roomId);
        break;

      case 'room:deleted':
        await _closeRoom(roomId);
        state = state.copyWith(error: 'The host deleted a room you were in.');
        break;

      case 'room:peer-joined':
        final raw = e['peer'];
        if (raw is Map<String, dynamic>) {
          final peer = VoiceParticipant.fromJson(raw);
          _updateSession(roomId, (s) {
            final others = s.participants.where((p) => p.peerId != peer.peerId);
            return s.copyWith(participants: [...others, peer]);
          });
          // The newcomer sends the offer; we wait for it.
        }
        break;

      case 'room:peer-left':
        final peerId = e['peerId']?.toString();
        if (peerId != null) {
          await _closeLink(roomId, peerId);
          _updateSession(
            roomId,
            (s) => s.copyWith(
              participants: s.participants
                  .where((p) => p.peerId != peerId)
                  .toList(),
            ),
          );
        }
        break;

      case 'room:peer-muted':
        final peerId = e['peerId']?.toString();
        if (peerId != null) {
          final muted = e['muted'] != false;
          _updateParticipant(
            roomId,
            peerId,
            (p) => p.copyWith(
              muted: muted,
              listening: e['listening'] == true,
              speaking: muted ? false : p.speaking,
            ),
          );
        }
        break;

      case 'rtc:signal':
        final peerId = e['from']?.toString();
        final data = e['data'];
        if (peerId != null && data is Map) {
          await _onSignal(roomId, peerId, Map<String, dynamic>.from(data));
        }
        break;
    }
  }

  Future<void> _onRoomJoined(Map<String, dynamic> e) async {
    final roomId = e['roomId']?.toString();
    if (roomId == null) return;

    // Joined through some other path: still bring up audio.
    if (_localStream == null) {
      final micOk = await _ensureMicrophone();
      state = state.copyWith(micAvailable: micOk);
    }

    final peers = <VoiceParticipant>[];
    final raw = e['peers'];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          peers.add(VoiceParticipant.fromJson(item));
        }
      }
    }

    _log(
      'Joined room $roomId as ${e['selfId']} '
      '(mic: ${_micTrack != null ? 'ready' : 'none'}); '
      'offering to ${peers.map((p) => p.name).toList()}',
    );

    // A rejoin replaces any stale connections in this room.
    for (final peerId in (_links[roomId]?.keys.toList() ?? <String>[])) {
      await _closeLink(roomId, peerId);
    }

    _putSession(
      VoiceRoomSession(
        roomId: roomId,
        roomName: e['roomName']?.toString(),
        selfId: e['selfId']?.toString(),
        status: VoiceStatus.connected,
        participants: peers,
      ),
    );

    _startLevelMonitor();
    _startDiagnostics();

    for (final peer in peers) {
      await _offerTo(roomId, peer.peerId);
    }

    // The first room you join is the one you hear. Joining more rooms
    // keeps them silent until you switch to them.
    final active = state.activeRoomId;
    if (_activateOnJoin.remove(roomId) ||
        active == null ||
        !state.isInRoom(active)) {
      await setActiveRoom(roomId);
    } else {
      _reportVoiceState(roomId);
    }

    // Keep the call alive when the app is backgrounded or the screen locks.
    await VoiceBackgroundService.start(
      room: _notificationTitle(),
      micOn: state.activeRoomId != null && !state.localMuted,
      audioOn: state.activeRoomId != null,
    );
  }

  // ==========================================================
  // AUDIO ROUTING
  // ==========================================================

  /// Applies the "one active room" rule to every connection: only the
  /// active room is audible and only it receives the mic.
  Future<void> _applyRouting() async {
    for (final roomEntry in _links.entries.toList()) {
      for (final link in roomEntry.value.values.toList()) {
        await _routeLink(roomEntry.key, link);
      }
    }
  }

  Future<void> _routeLink(String roomId, _PeerLink link) async {
    final listening = state.isActive(roomId);
    for (final track in link.remoteAudio) {
      track.enabled = listening;
    }

    final transmit = state.isTransmitting(roomId);
    final sender = link.sender;
    if (sender == null || link.transmitting == transmit) return;

    try {
      await sender.replaceTrack(transmit ? _micTrack : null);
      link.transmitting = transmit;
      _log(
        '[$roomId] mic ${transmit ? 'ATTACHED' : 'detached'} '
        '(track ${_micTrack?.id}, enabled ${_micTrack?.enabled})',
      );
    } catch (error) {
      _log('replaceTrack failed: $error');
    }
  }

  /// Tells the room whether you are listening and whether it can hear you.
  void _reportVoiceState(String roomId) {
    if (!state.isInRoom(roomId)) return;
    _send({
      'type': 'room:mute',
      'roomId': roomId,
      'muted': !state.isTransmitting(roomId),
      'listening': state.isActive(roomId),
    });
  }

  // ==========================================================
  // WEBRTC
  // ==========================================================

  Future<_PeerLink> _linkFor(String roomId, String peerId) async {
    final roomLinks = _links.putIfAbsent(roomId, () => {});
    final existing = roomLinks[peerId];
    if (existing != null) return existing;

    await _ensureWebRtc();
    final pc = await createPeerConnection(_rtcConfig);
    final link = _PeerLink(pc);
    roomLinks[peerId] = link;

    final stream = _localStream;
    final track = _micTrack;
    if (stream != null && track != null) {
      link.sender = await pc.addTrack(track, stream);
    } else {
      // Listen-only: still negotiate an audio line to receive on.
      await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
    }

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      _sendSignal(roomId, peerId, {
        'kind': 'candidate',
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };

    pc.onIceConnectionState = (iceState) {
      _log('[$roomId] $peerId ICE: $iceState');
    };

    pc.onConnectionState = (connectionState) {
      _log('[$roomId] $peerId: $connectionState');
      _updateParticipant(
        roomId,
        peerId,
        (p) => p.copyWith(connection: connectionState),
      );
    };

    // Remote audio plays automatically on iOS/Android; keep a handle so
    // inactive rooms can be silenced.
    pc.onTrack = (event) {
      if (event.track.kind != 'audio') return;
      event.track.enabled = state.isActive(roomId);
      link.remoteAudio.add(event.track);
      _log(
        '[$roomId] remote audio from $peerId '
        '(track ${event.track.id}, playing ${event.track.enabled})',
      );
    };

    // New connections start silent unless this is the active room.
    await _routeLink(roomId, link);

    return link;
  }

  Future<void> _offerTo(String roomId, String peerId) async {
    final link = await _linkFor(roomId, peerId);
    final offer = await link.pc.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
    });
    await link.pc.setLocalDescription(offer);
    _sendSignal(roomId, peerId, {
      'kind': 'offer',
      'sdp': offer.sdp,
      'type': offer.type,
    });
  }

  Future<void> _onSignal(
    String roomId,
    String peerId,
    Map<String, dynamic> data,
  ) async {
    if (data['kind'] != 'candidate') {
      _log('[$roomId] got ${data['kind']} from $peerId');
    }
    switch (data['kind']) {
      case 'offer':
        final link = await _linkFor(roomId, peerId);
        await link.pc.setRemoteDescription(
          RTCSessionDescription(data['sdp'] as String?, 'offer'),
        );
        link.remoteDescriptionSet = true;
        await _flushCandidates(link);

        final answer = await link.pc.createAnswer({
          'offerToReceiveAudio': true,
          'offerToReceiveVideo': false,
        });
        await link.pc.setLocalDescription(answer);
        _sendSignal(roomId, peerId, {
          'kind': 'answer',
          'sdp': answer.sdp,
          'type': answer.type,
        });
        break;

      case 'answer':
        final link = _links[roomId]?[peerId];
        if (link == null) return;
        await link.pc.setRemoteDescription(
          RTCSessionDescription(data['sdp'] as String?, 'answer'),
        );
        link.remoteDescriptionSet = true;
        await _flushCandidates(link);
        break;

      case 'candidate':
        final candidate = RTCIceCandidate(
          data['candidate'] as String?,
          data['sdpMid'] as String?,
          (data['sdpMLineIndex'] as num?)?.toInt(),
        );
        final link = _links[roomId]?[peerId] ?? await _linkFor(roomId, peerId);
        if (link.remoteDescriptionSet) {
          await link.pc.addCandidate(candidate);
        } else {
          link.pendingCandidates.add(candidate);
        }
        break;
    }
  }

  Future<void> _flushCandidates(_PeerLink link) async {
    for (final candidate in link.pendingCandidates) {
      await link.pc.addCandidate(candidate);
    }
    link.pendingCandidates.clear();
  }

  void _sendSignal(String roomId, String peerId, Map<String, dynamic> data) {
    if (data['kind'] != 'candidate') {
      _log('[$roomId] send ${data['kind']} to $peerId');
    } else {
      _log('[$roomId] send candidate to $peerId: ${data['candidate']}');
    }
    _send({'type': 'rtc:signal', 'roomId': roomId, 'to': peerId, 'data': data});
  }

  void _send(Map<String, dynamic> message) {
    switch (_transport) {
      case _Transport.host:
        ref.read(commslyServerProvider).hostSend(message);
        break;
      case _Transport.client:
        ref.read(commslyClientProvider.notifier).sendVoiceMessage(message);
        break;
      case null:
        break;
    }
  }

  // ==========================================================
  // MICROPHONE
  // ==========================================================

  // ==========================================================
  // WEBRTC SETUP
  // ==========================================================

  static const _platform = MethodChannel('commsly/platform');
  Future<void>? _webRtcReady;

  /// Initializes WebRTC, then lets it use every network interface,
  /// including this phone's own hotspot (see MainActivity). Must run before
  /// the first peer connection: field trials are read when one is built.
  Future<void> _ensureWebRtc() => _webRtcReady ??= () async {
    // Use WebRTC's own echo canceller and noise suppression instead of the
    // phone's built-in ones. Built-in AEC on many Android phones (Xiaomi
    // included) suppresses the local mic whenever the other side is heard,
    // so only one person gets through at a time and voices cut in and out.
    await WebRTC.initialize(
      options: {'androidUseHardwareAudioProcessing': false},
    );
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _platform.invokeMethod<bool>('enableAllNetworkInterfaces');
        _log('All network interfaces enabled (hotspot support)');
      } catch (error) {
        _log('Could not enable all network interfaces: $error');
      }
    }
  }();

  Future<bool> _ensureMicrophone() async {
    if (_localStream != null) return true;
    await _ensureWebRtc();

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final status = await Permission.microphone.request();
        if (!status.isGranted) return false;
      }
      // On iOS getUserMedia shows the system microphone prompt.

      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      });

      _log(
        'Mic captured: ${_localStream!.getAudioTracks().length} audio track(s), '
        'id ${_micTrack?.id}',
      );
      _applyLocalMute(true);

      // Follow earphones/headsets as they're plugged in or unplugged.
      navigator.mediaDevices.ondevicechange = (_) => _scheduleAudioRoute();
      _lastAudioDevices = null;
      await _routeAudio();

      return true;
    } catch (error) {
      _log('Microphone unavailable: $error');
      _localStream = null;
      return false;
    }
  }

  void _applyLocalMute(bool muted) {
    _micTrack?.enabled = !muted;
  }

  // ==========================================================
  // AUDIO ROUTING (speaker / earphones / Bluetooth)
  // ==========================================================

  Timer? _routeDebounce;
  String? _lastAudioDevices;

  void _scheduleAudioRoute() {
    _routeDebounce?.cancel();
    _routeDebounce = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_routeAudio()),
    );
  }

  /// Bluetooth headset first, then wired earphones, otherwise the
  /// loudspeaker. Android moves the microphone with the output, so a
  /// headset's own mic is used while it's connected.
  ///
  /// Never force the speaker on: that pins the output, and earphones
  /// plugged in later would be ignored.
  Future<void> _routeAudio() async {
    if (_localStream == null) return;

    try {
      // Re-route only when the set of devices actually changed; our own
      // selection also fires a device-change event.
      final devices = await navigator.mediaDevices.enumerateDevices();
      final signature =
          (devices
                  .where(
                    (d) => d.kind == 'audiooutput' || d.kind == 'audioinput',
                  )
                  .map((d) => '${d.kind}:${d.deviceId}')
                  .toList()
                ..sort())
              .join('|');
      if (signature == _lastAudioDevices) return;
      _lastAudioDevices = signature;

      await Helper.setSpeakerphoneOnButPreferBluetooth();
      _log('Audio route updated: $signature');
    } catch (error) {
      _log('Audio routing failed: $error');
    }
  }

  Future<void> _releaseMicrophone() async {
    navigator.mediaDevices.ondevicechange = null;
    _routeDebounce?.cancel();
    _lastAudioDevices = null;

    final stream = _localStream;
    _localStream = null;
    if (stream == null) return;
    for (final track in stream.getTracks()) {
      await track.stop();
    }
    await stream.dispose();
  }

  // ==========================================================
  // SPEAKING INDICATORS (active room only)
  // ==========================================================

  // ==========================================================
  // DIAGNOSTICS
  // ==========================================================

  /// Every 3s, logs per connection: state, the ICE route, and whether
  /// audio bytes are actually going out and coming in. Shows exactly where
  /// audio stops (mic, network, or playback).
  void _startDiagnostics() {
    if (!_diagnostics) return;
    _diagTimer ??= Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_logDiagnostics()),
    );
  }

  Future<void> _logDiagnostics() async {
    for (final roomEntry in _links.entries.toList()) {
      for (final entry in roomEntry.value.entries.toList()) {
        final link = entry.value;
        try {
          final reports = await link.pc.getStats();
          num? sent, recv, pktsLost, inLevel, micLevel, jitter;
          num concealed = 0, samples = 0;
          String route = 'none';
          final candidates = <String, String>{};
          for (final r in reports) {
            final v = r.values;
            if (r.type == 'local-candidate' || r.type == 'remote-candidate') {
              candidates[r.id] =
                  '${v['candidateType']} ${v['address'] ?? v['ip']}:${v['port']} '
                  '${v['networkType'] ?? ''}';
            }
          }
          for (final r in reports) {
            final v = r.values;
            final kind = v['kind'] ?? v['mediaType'];
            if (r.type == 'outbound-rtp' && kind == 'audio') {
              sent = v['bytesSent'] as num?;
            } else if (r.type == 'inbound-rtp' && kind == 'audio') {
              recv = v['bytesReceived'] as num?;
              pktsLost = v['packetsLost'] as num?;
              inLevel = v['audioLevel'] as num?;
              jitter = v['jitter'] as num?;
              concealed = (v['concealedSamples'] as num?) ?? 0;
              samples = (v['totalSamplesReceived'] as num?) ?? 0;
            } else if (r.type == 'media-source' && kind == 'audio') {
              micLevel = v['audioLevel'] as num?;
            } else if (r.type == 'candidate-pair' &&
                (v['nominated'] == true || v['selected'] == true) &&
                v['state'] == 'succeeded') {
              route =
                  '${candidates[v['localCandidateId']]} -> '
                  '${candidates[v['remoteCandidateId']]}';
            }
          }
          // Share of audio played in the last interval that had to be
          // made up because packets arrived late or not at all.
          final dSamples = samples - link.lastSamples;
          final dConcealed = concealed - link.lastConcealed;
          link.lastSamples = samples;
          link.lastConcealed = concealed;
          final concealedPct = dSamples > 0
              ? (100 * dConcealed / dSamples).toStringAsFixed(1)
              : '-';
          _log(
            '[${roomEntry.key}] ${entry.key}: '
            'conn=${link.pc.connectionState?.name} '
            'ice=${link.pc.iceConnectionState?.name} '
            'route=($route) '
            'sent=${sent ?? '-'}B recv=${recv ?? '-'}B lost=${pktsLost ?? '-'} '
            'micLevel=${micLevel ?? '-'} inLevel=${inLevel ?? '-'} '
            'jitterMs=${jitter == null ? '-' : (jitter * 1000).round()} '
            'concealed=$concealedPct% '
            'attached=${link.transmitting} '
            'remoteTracks=${link.remoteAudio.length} '
            'active=${state.isActive(roomEntry.key)} muted=${state.localMuted}',
          );
        } catch (error) {
          _log('[${roomEntry.key}] ${entry.key}: stats failed: $error');
        }
      }
    }
  }

  void _startLevelMonitor() {
    _levelTimer ??= Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => unawaited(_sampleLevels()),
    );
  }

  Future<void> _sampleLevels() async {
    final roomId = state.activeRoomId;
    if (roomId == null || !state.isInRoom(roomId)) return;

    double localLevel = 0;
    final remoteSpeaking = <String, bool>{};

    for (final entry in (_links[roomId] ?? {}).entries.toList()) {
      try {
        final reports = await entry.value.pc.getStats();
        double inbound = 0;

        for (final report in reports) {
          final level = (report.values['audioLevel'] as num?)?.toDouble();
          if (level == null) continue;

          if (report.type == 'inbound-rtp') {
            if (level > inbound) inbound = level;
          } else if (report.type == 'media-source') {
            if (level > localLevel) localLevel = level;
          }
        }

        remoteSpeaking[entry.key] = inbound > _speakingThreshold;
      } catch (_) {
        // Connection closed mid-sample.
      }
    }

    final session = state.session(roomId);
    if (session == null) return;

    final localSpeaking =
        state.isTransmitting(roomId) && localLevel > _speakingThreshold;

    var changed = localSpeaking != state.localSpeaking;
    final participants = session.participants.map((p) {
      final speaking = !p.muted && (remoteSpeaking[p.peerId] ?? false);
      if (speaking == p.speaking) return p;
      changed = true;
      return p.copyWith(speaking: speaking);
    }).toList();

    if (changed) {
      state = state.copyWith(
        localSpeaking: localSpeaking,
        rooms: {
          ...state.rooms,
          roomId: session.copyWith(participants: participants),
        },
      );
    }
  }

  // ==========================================================
  // STATE HELPERS
  // ==========================================================

  void _putSession(VoiceRoomSession session) {
    state = state.copyWith(rooms: {...state.rooms, session.roomId: session});
  }

  void _updateSession(
    String roomId,
    VoiceRoomSession Function(VoiceRoomSession) update,
  ) {
    final session = state.rooms[roomId];
    if (session == null) return;
    _putSession(update(session));
  }

  void _updateParticipant(
    String roomId,
    String peerId,
    VoiceParticipant Function(VoiceParticipant) update,
  ) {
    _updateSession(
      roomId,
      (s) => s.copyWith(
        participants: s.participants
            .map((p) => p.peerId == peerId ? update(p) : p)
            .toList(),
      ),
    );
  }

  String _notificationTitle() {
    final active = state.activeRoomId;
    final name = active == null ? null : state.session(active)?.roomName;
    final count = state.rooms.length;
    if (name == null) return '$count room${count == 1 ? '' : 's'}';
    return count > 1 ? '$name (+${count - 1} more)' : name;
  }

  void _updateBackgroundService() {
    unawaited(
      VoiceBackgroundService.update(
        room: _notificationTitle(),
        micOn: state.activeRoomId != null && !state.localMuted,
        audioOn: state.activeRoomId != null,
      ),
    );
  }

  // ==========================================================
  // TEARDOWN
  // ==========================================================

  Future<void> _closeLink(String roomId, String peerId) async {
    final link = _links[roomId]?.remove(peerId);
    if (link == null) return;
    try {
      await link.pc.close();
      await link.pc.dispose();
    } catch (error) {
      _log('Error closing peer $peerId: $error');
    }
  }

  /// Closes one room. When it was the last, releases the mic and stops
  /// the background service.
  Future<void> _closeRoom(String roomId) async {
    for (final peerId in (_links[roomId]?.keys.toList() ?? <String>[])) {
      await _closeLink(roomId, peerId);
    }
    _links.remove(roomId);

    if (!state.rooms.containsKey(roomId)) return;

    final rooms = {...state.rooms}..remove(roomId);
    final wasActive = state.activeRoomId == roomId;

    if (wasActive) _applyLocalMute(true);

    state = state.copyWith(
      rooms: rooms,
      clearActiveRoom: wasActive,
      localMuted: wasActive ? true : state.localMuted,
      localSpeaking: wasActive ? false : state.localSpeaking,
    );

    if (rooms.isEmpty) {
      await _closeAll();
    } else {
      _updateBackgroundService();
    }
  }

  Future<void> _closeAll() async {
    _diagTimer?.cancel();
    _diagTimer = null;
    _levelTimer?.cancel();
    _levelTimer = null;

    for (final roomId in _links.keys.toList()) {
      for (final peerId in (_links[roomId]?.keys.toList() ?? <String>[])) {
        await _closeLink(roomId, peerId);
      }
    }
    _links.clear();
    _transport = null;

    await VoiceBackgroundService.stop();
    await _releaseMicrophone();

    state = VoiceRoomState(error: state.error);
  }
}
