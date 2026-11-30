import 'dart:async';

import 'package:commsly/core/network/server/commsly_client_provider.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The host's live room list, fed by the room:list messages the server
/// sends to the host just like any client.
class HostRoomsNotifier extends Notifier<List<ClientRoom>> {
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  List<ClientRoom> build() {
    final server = ref.read(commslyServerProvider);

    _sub = server.hostEvents.listen((event) {
      if (event['type'] == 'room:list') {
        state = _parse(event['rooms']);
      } else if (event['type'] == 'voice:reset') {
        state = const [];
      }
    });
    ref.onDispose(() => _sub?.cancel());

    // Seed with whatever already exists.
    return _parse(server.hostRoomList());
  }

  static List<ClientRoom> _parse(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) ClientRoom.fromJson(item),
    ];
  }
}

final hostRoomsProvider = NotifierProvider<HostRoomsNotifier, List<ClientRoom>>(
  HostRoomsNotifier.new,
);

/// Every room on the server you're in, for host and clients alike.
final roomListProvider = Provider<List<ClientRoom>>((ref) {
  final hosting = ref.watch(
    serverControllerProvider.select((server) => server.isRunning),
  );
  if (hosting) return ref.watch(hostRoomsProvider);
  return ref.watch(commslyClientProvider.select((client) => client.rooms));
});

/// True while you host a server or are connected to one.
final isOnServerProvider = Provider<bool>((ref) {
  final hosting = ref.watch(
    serverControllerProvider.select((server) => server.isRunning),
  );
  final connected = ref.watch(
    commslyClientProvider.select((client) => client.isConnected),
  );
  return hosting || connected;
});

/// Name of the server you're on, if any.
final currentServerNameProvider = Provider<String?>((ref) {
  final server = ref.watch(serverControllerProvider);
  if (server.isRunning) return server.deviceName;
  return ref.watch(commslyClientProvider.select((c) => c.server?.name));
});

/// How many people have joined the server you're hosting. The server
/// sends the host a room list whenever someone joins or leaves, so this
/// refreshes on each one.
class HostMemberCountNotifier extends Notifier<int> {
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  int build() {
    final server = ref.read(commslyServerProvider);
    _sub = server.hostEvents.listen((event) {
      if (event['type'] == 'room:list') state = server.memberCount;
      if (event['type'] == 'voice:reset') state = 0;
    });
    ref.onDispose(() => _sub?.cancel());
    return server.memberCount;
  }
}

final hostMemberCountProvider = NotifierProvider<HostMemberCountNotifier, int>(
  HostMemberCountNotifier.new,
);
