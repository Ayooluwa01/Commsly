import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// ============================================================
// PEER
// ============================================================

/// Anyone taking part in the server: a remote client (over a WebSocket)
/// or the host device itself (in-process, via [CommslyServer.hostEvents]).
class CommslyPeer {
  final String id;
  final String name;
  final bool isHost;

  final void Function(Map<String, dynamic> data) deliver;

  CommslyPeer({
    required this.id,
    required this.name,
    required this.isHost,
    required this.deliver,
  });

  void send(Map<String, dynamic> data) => deliver(data);
}

/// A peer's voice state inside one room. A peer can be in several rooms
/// but listens to (and talks in) only one of them at a time.
class PeerRoomState {
  bool muted = true;
  bool listening = false;
}

// ============================================================
// ROOM
// ============================================================

class CommslyRoom {
  final String id;
  String name;
  final Map<CommslyPeer, PeerRoomState> _members = {};

  CommslyRoom({required this.id, required this.name});

  Iterable<CommslyPeer> get peers => _members.keys;
  bool contains(CommslyPeer peer) => _members.containsKey(peer);
  PeerRoomState? stateOf(CommslyPeer peer) => _members[peer];

  bool get hostJoined => peers.any((peer) => peer.isHost);
  int get memberCount => _members.length;

  Map<String, dynamic> peerJson(CommslyPeer peer) {
    final state = _members[peer];
    return {
      'peerId': peer.id,
      'name': peer.name,
      'isHost': peer.isHost,
      'muted': state?.muted ?? true,
      'listening': state?.listening ?? false,
    };
  }
}

// ============================================================
// SERVER
// ============================================================

class CommslyServer {
  static const int port = 8765;
  static const String serviceType = '_commsly._tcp';
  static const String hostPeerId = 'host';

  HttpServer? _server;
  BonsoirBroadcast? _broadcast;

  final Map<WebSocketChannel, CommslyPeer> _clients = {};
  final Map<String, CommslyRoom> _rooms = {};

  CommslyPeer? _hostPeer;
  final StreamController<Map<String, dynamic>> _hostEvents =
      StreamController<Map<String, dynamic>>.broadcast();

  String? _serverName;
  String? _serverPin;
  bool _isStarting = false;

  bool get isRunning => _server != null;
  int get memberCount => _clients.length;
  List<CommslyRoom> get rooms => List.unmodifiable(_rooms.values);

  /// Room list as the host sees it (same shape clients receive).
  List<Map<String, dynamic>> hostRoomList() {
    final host = _hostPeer;
    return _rooms.values
        .map(
          (room) => {
            'id': room.id,
            'name': room.name,
            'memberCount': room.memberCount,
            'isJoined': host != null && room.contains(host),
          },
        )
        .toList();
  }

  /// Messages addressed to the host device (room presence, WebRTC signals).
  Stream<Map<String, dynamic>> get hostEvents => _hostEvents.stream;

  /// [deviceName] is the server name others discover; [hostName] is the
  /// host's own display name inside rooms.
  Future<bool> startServer({
    required String deviceName,
    String? hostName,
    String? pin,
  }) async {
    if (isRunning || _isStarting) return false;
    _isStarting = true;

    try {
      _serverName = deviceName.trim();
      _serverPin = pin?.trim().isNotEmpty == true ? pin!.trim() : null;

      _hostPeer = CommslyPeer(
        id: hostPeerId,
        name: hostName?.trim().isNotEmpty == true
            ? hostName!.trim()
            : _serverName!,
        isHost: true,
        deliver: (data) {
          if (!_hostEvents.isClosed) _hostEvents.add(data);
        },
      );

      final handler = webSocketHandler((socket, _) {
        developer.log('Client socket opened');

        socket.stream.listen(
          (message) => _onSocketMessage(socket, message),
          onDone: () => _disconnectClient(socket),
          onError: (Object error) {
            developer.log('Socket error: $error');
            _disconnectClient(socket);
          },
        );
      });

      _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);

      final service = BonsoirService(
        name: _serverName!,
        type: serviceType,
        port: _server!.port,
      );
      _broadcast = BonsoirBroadcast(service: service);
      await _broadcast!.initialize();
      await _broadcast!.start();
      developer.log('Server started: $_serverName');
      return true;
    } catch (error, stackTrace) {
      developer.log(
        'Unable to start server',
        error: error,
        stackTrace: stackTrace,
      );

      await stop();
      return false;
    } finally {
      _isStarting = false;
    }
  }

  // ------------------------------------------
  // INCOMING SOCKET MESSAGES
  // ------------------------------------------

  void _onSocketMessage(WebSocketChannel socket, dynamic message) {
    try {
      final data = jsonDecode(message.toString());

      if (data is! Map<String, dynamic>) {
        _sendSocket(socket, {
          'type': 'server:error',
          'message': 'Invalid message',
        });
        return;
      }

      final peer = _clients[socket];

      // Join the server first.
      if (data['type'] == 'server:join') {
        if (peer != null) return;
        _handleServerJoin(socket, data);
        return;
      }

      // All other actions require membership.
      if (peer == null) {
        _sendSocket(socket, {
          'type': 'server:rejected',
          'message': 'Join the server first',
        });
        return;
      }

      _handlePeerMessage(peer, data);
    } catch (error) {
      developer.log('Message processing error: $error');

      _sendSocket(socket, {
        'type': 'server:error',
        'message': 'Invalid request',
      });
    }
  }

  void _handleServerJoin(WebSocketChannel socket, Map<String, dynamic> data) {
    final displayName = data['name'];

    if (displayName is! String || displayName.trim().isEmpty) {
      _sendSocket(socket, {
        'type': 'server:rejected',
        'message': 'Display name is required',
      });
      return;
    }

    if (_serverPin != null && data['pin'] != _serverPin) {
      _sendSocket(socket, {
        'type': 'server:rejected',
        'code': 'INVALID_PIN',
        'message': 'Incorrect server PIN',
      });
      return;
    }

    final peer = CommslyPeer(
      id: const Uuid().v4(),
      name: displayName.trim(),
      isHost: false,
      deliver: (payload) => _sendSocket(socket, payload),
    );

    _clients[socket] = peer;

    peer.send({
      'type': 'server:joined',
      'serverName': _serverName,
      'peerId': peer.id,
    });

    _sendRoomList(peer);
    _broadcastRoomLists();

    developer.log('Member joined: ${peer.name}');
  }

  /// Handles a message from a peer that has joined the server.
  /// Used for remote clients and, via [hostSend], for the host.
  void _handlePeerMessage(CommslyPeer peer, Map<String, dynamic> data) {
    final type = data['type'];
    final roomId = data['roomId'];

    if (type == 'room:list') {
      _sendRoomList(peer);
      return;
    }

    // Anyone in the server can create a room; they join it right away.
    if (type == 'room:create') {
      final name = data['name'];
      final roomId = _addRoom(name is String ? name : '');
      if (roomId == null) {
        peer.send({
          'type': 'room:error',
          'code': 'CREATE_FAILED',
          'message': 'A room with that name already exists.',
        });
        return;
      }
      _joinRoom(peer, roomId);
      return;
    }

    if (roomId is! String) {
      peer.send({'type': 'room:error', 'message': 'Room ID is required'});
      return;
    }

    switch (type) {
      case 'room:join':
        _joinRoom(peer, roomId);
        break;

      case 'room:leave':
        _leaveRoom(peer, roomId);
        break;

      case 'room:mute':
        _setVoiceState(
          peer,
          roomId,
          muted: data['muted'] != false,
          listening: data['listening'] == true,
        );
        break;

      case 'rtc:signal':
        _relaySignal(peer, roomId, data['to'], data['data']);
        break;

      default:
        peer.send({'type': 'server:error', 'message': 'Unknown event type'});
    }
  }

  // ------------------------------------------
  // HOST: IN-PROCESS MESSAGES
  // ------------------------------------------

  /// Lets the host device speak the same protocol as remote clients
  /// (room:mute, rtc:signal, ...) without a socket.
  void hostSend(Map<String, dynamic> data) {
    final host = _hostPeer;
    if (!isRunning || host == null) return;
    _handlePeerMessage(host, data);
  }

  // ------------------------------------------
  // HOST: CREATE ROOM
  // ------------------------------------------

  bool createRoom({required String roomId, required String roomName}) =>
      _addRoom(roomName, id: roomId) != null;

  /// Adds a room and returns its id, or null if the name is empty or
  /// already taken (case-insensitive).
  String? _addRoom(String roomName, {String? id}) {
    if (!isRunning) return null;
    final name = roomName.trim();
    final roomId = (id ?? const Uuid().v4()).trim();
    if (roomId.isEmpty || name.isEmpty || name.length > 40) return null;
    if (_rooms.containsKey(roomId)) return null;
    if (_rooms.values.any(
      (room) => room.name.toLowerCase() == name.toLowerCase(),
    )) {
      return null;
    }
    _rooms[roomId] = CommslyRoom(id: roomId, name: name);
    _broadcastRoomLists();
    developer.log('Room created: $name ($roomId)');
    return roomId;
  }

  // ------------------------------------------
  // HOST: DELETE ROOM
  // ------------------------------------------

  bool deleteRoom(String roomId) {
    final room = _rooms.remove(roomId);
    if (room == null) return false;

    for (final peer in room.peers) {
      peer.send({'type': 'room:deleted', 'roomId': roomId});
    }

    _broadcastRoomLists();

    developer.log('Room deleted: ${room.name}');
    return true;
  }

  // ------------------------------------------
  // HOST: JOIN / LEAVE ROOM
  // ------------------------------------------

  bool hostJoinRoom(String roomId) {
    final host = _hostPeer;
    if (!isRunning || host == null) return false;
    final room = _rooms[roomId];
    if (room == null) return false;
    _joinRoom(host, roomId);
    return true;
  }

  bool hostLeaveRoom(String roomId) {
    final host = _hostPeer;
    if (!isRunning || host == null) return false;
    final room = _rooms[roomId];
    if (room == null) return false;
    if (!room.contains(host)) return true;
    _leaveRoom(host, roomId);
    return true;
  }

  // ------------------------------------------
  // ROOM MEMBERSHIP
  // ------------------------------------------

  void _joinRoom(CommslyPeer peer, String roomId) {
    final room = _rooms[roomId];
    if (room == null) {
      peer.send({'type': 'room:error', 'message': 'Room does not exist'});
      return;
    }

    // A repeat join (e.g. the app lost its voice session) is a clean
    // rejoin so the others drop their stale connections to this peer.
    if (room.contains(peer)) {
      _removeFromRoom(peer, room, notifySelf: false, broadcast: false);
    }

    final existing = room.peers.map(room.peerJson).toList();

    // Everyone joins muted and not listening; the app reports its real
    // state right after with room:mute.
    room._members[peer] = PeerRoomState();

    peer.send({
      'type': 'room:joined',
      'roomId': room.id,
      'roomName': room.name,
      'selfId': peer.id,
      'peers': existing,
    });

    for (final other in room.peers) {
      if (identical(other, peer)) continue;
      other.send({
        'type': 'room:peer-joined',
        'roomId': room.id,
        'peer': room.peerJson(peer),
      });
    }

    _broadcastRoomLists();
    developer.log('${peer.name} joined room: ${room.name}');
  }

  void _leaveRoom(CommslyPeer peer, String roomId) {
    final room = _rooms[roomId];
    if (room == null || !room.contains(peer)) {
      peer.send({'type': 'room:error', 'message': 'You are not in this room'});
      return;
    }
    _removeFromRoom(peer, room, notifySelf: true);
    developer.log('${peer.name} left room: ${room.name}');
  }

  void _removeFromRoom(
    CommslyPeer peer,
    CommslyRoom room, {
    required bool notifySelf,
    bool broadcast = true,
  }) {
    if (room._members.remove(peer) == null) return;

    if (notifySelf) {
      peer.send({'type': 'room:left', 'roomId': room.id});
    }

    for (final other in room.peers) {
      other.send({
        'type': 'room:peer-left',
        'roomId': room.id,
        'peerId': peer.id,
      });
    }

    if (broadcast) _broadcastRoomLists();
  }

  // ------------------------------------------
  // VOICE: MUTE STATE AND SIGNALING RELAY
  // ------------------------------------------

  void _setVoiceState(
    CommslyPeer peer,
    String roomId, {
    required bool muted,
    required bool listening,
  }) {
    final room = _rooms[roomId];
    final state = room?.stateOf(peer);
    if (room == null || state == null) return;

    state
      ..muted = muted
      ..listening = listening;

    for (final other in room.peers) {
      if (identical(other, peer)) continue;
      other.send({
        'type': 'room:peer-muted',
        'roomId': roomId,
        'peerId': peer.id,
        'muted': muted,
        'listening': listening,
      });
    }
  }

  /// Forwards an SDP offer/answer or ICE candidate to another peer in
  /// the same room. The server never inspects the payload.
  void _relaySignal(
    CommslyPeer from,
    String roomId,
    dynamic to,
    dynamic payload,
  ) {
    final room = _rooms[roomId];
    if (room == null || !room.contains(from)) return;
    if (to is! String || payload is! Map) return;

    final target = room.peers.where((p) => p.id == to).firstOrNull;
    if (target == null) return;

    target.send({
      'type': 'rtc:signal',
      'roomId': roomId,
      'from': from.id,
      'data': payload,
    });
  }

  // ------------------------------------------
  // ROOM LIST AND BROADCASTING
  // ------------------------------------------

  void _sendRoomList(CommslyPeer peer) {
    peer.send({
      'type': 'room:list',
      'rooms': _rooms.values.map((room) {
        return {
          'id': room.id,
          'name': room.name,
          'memberCount': room.memberCount,
          'isJoined': room.contains(peer),
        };
      }).toList(),
    });
  }

  void _broadcastRoomLists() {
    for (final peer in _clients.values.toList()) {
      _sendRoomList(peer);
    }
    // The host's UI listens for this too, so its room list stays live.
    final host = _hostPeer;
    if (host != null) _sendRoomList(host);
  }

  void _sendSocket(WebSocketChannel socket, Map<String, dynamic> data) {
    try {
      socket.sink.add(jsonEncode(data));
    } catch (error) {
      developer.log('Failed to send message: $error');
    }
  }

  // ------------------------------------------
  // DISCONNECT
  // ------------------------------------------

  void _disconnectClient(WebSocketChannel socket) {
    final peer = _clients.remove(socket);
    if (peer != null) {
      for (final room in _rooms.values) {
        _removeFromRoom(peer, room, notifySelf: false, broadcast: false);
      }
    }
    _broadcastRoomLists();
    developer.log('Client disconnected');
  }

  // ------------------------------------------
  // STOP SERVER
  // ------------------------------------------

  Future<void> stop() async {
    for (final client in _clients.keys.toList()) {
      try {
        _sendSocket(client, {
          'type': 'server:ended',
          'message': 'The host ended the server',
        });

        await client.sink.close();
      } catch (error) {
        developer.log('Error closing client: $error');
      }
    }

    _clients.clear();
    _rooms.clear();

    // Tell the host's own voice session to shut down.
    _hostPeer?.send({'type': 'voice:reset'});
    _hostPeer = null;

    try {
      await _broadcast?.stop();
    } finally {
      _broadcast = null;

      await _server?.close(force: true);
      _server = null;

      _serverName = null;
      _serverPin = null;
    }

    developer.log('Commsly server stopped');
  }
}
