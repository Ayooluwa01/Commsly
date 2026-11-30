import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/core/widgets/bottom_nav.dart';

import 'package:commsly/features/screens/home/screens/home_screen.dart';
import 'package:commsly/features/screens/home/screens/create_server_screen.dart';
import 'package:commsly/features/screens/home/screens/join_server_screen.dart';

import 'package:commsly/features/screens/rooms/screen/rooms_screen.dart';
import 'package:commsly/features/screens/rooms/screen/room_detail_screen.dart';

import 'package:commsly/features/screens/connected/screen/connected_screen.dart';
import 'package:commsly/features/screens/connected/screen/server_dashboard_screen.dart';

import 'package:commsly/features/screens/settings/screen/settings_screen.dart';

import 'package:commsly/features/screens/onboarding/onboarding_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();
final _homeNavigatorKey = GlobalKey<NavigatorState>();
final _roomsNavigatorKey = GlobalKey<NavigatorState>();
final _connectedNavigatorKey = GlobalKey<NavigatorState>();
final _settingsNavigatorKey = GlobalKey<NavigatorState>();

/// Every route uses a Material page from material_ui explicitly. go_router
/// only recognises the old `package:flutter/material.dart` MaterialApp when
/// picking page transitions, so without this, screens would lose the
/// standard Material slide-in transition.
Page<void> _page(GoRouterState state, Widget child) =>
    MaterialPage<void>(key: state.pageKey, child: child);

/// Built once at startup; [showWelcome] opens the tutorial first.
GoRouter createAppRouter({required bool showWelcome}) => GoRouter(
  navigatorKey: _rootNavigatorKey,
  initialLocation: showWelcome ? Routenames.welcome : Routenames.homescreen,
  routes: [
    GoRoute(
      path: Routenames.welcome,
      parentNavigatorKey: _rootNavigatorKey,
      pageBuilder: (context, state) => _page(
        state,
        OnboardingScreen(replay: state.uri.queryParameters['replay'] == '1'),
      ),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return BottomNav(navigationShell: navigationShell);
      },
      branches: [
        // 0 - HOME
        StatefulShellBranch(
          navigatorKey: _homeNavigatorKey,
          routes: [
            GoRoute(
              path: Routenames.homescreen,
              pageBuilder: (context, state) => _page(state, const HomeScreen()),
              routes: [
                GoRoute(
                  path: 'create-server',
                  parentNavigatorKey: _rootNavigatorKey,
                  pageBuilder: (context, state) =>
                      _page(state, const CreateServerScreen()),
                ),
                GoRoute(
                  path: 'join-server',
                  parentNavigatorKey: _rootNavigatorKey,
                  pageBuilder: (context, state) =>
                      _page(state, const JoinServerScreen()),
                ),
              ],
            ),
          ],
        ),

        // 1 - ROOMS
        StatefulShellBranch(
          navigatorKey: _roomsNavigatorKey,
          routes: [
            GoRoute(
              path: Routenames.rooms,
              pageBuilder: (context, state) =>
                  _page(state, const RoomsScreen()),
              routes: [
                GoRoute(
                  path: ':roomId',
                  parentNavigatorKey: _rootNavigatorKey,
                  pageBuilder: (context, state) {
                    final roomId = state.pathParameters['roomId'] ?? '';

                    final roomName =
                        state.uri.queryParameters['name'] ?? 'Room';

                    return _page(
                      state,
                      RoomDetailScreen(roomId: roomId, roomName: roomName),
                    );
                  },
                ),
              ],
            ),
          ],
        ),

        // 2 - CONNECTED
        StatefulShellBranch(
          navigatorKey: _connectedNavigatorKey,
          routes: [
            GoRoute(
              path: Routenames.connected,
              pageBuilder: (context, state) =>
                  _page(state, const ConnectedScreen()),
              routes: [
                GoRoute(
                  path: 'server-dashboard',
                  pageBuilder: (context, state) =>
                      _page(state, const ServerDashboardScreen()),
                ),
              ],
            ),
          ],
        ),

        // 3 - SETTINGS
        StatefulShellBranch(
          navigatorKey: _settingsNavigatorKey,
          routes: [
            GoRoute(
              path: Routenames.settings,
              pageBuilder: (context, state) =>
                  _page(state, const SettingsScreen()),
            ),
          ],
        ),
      ],
    ),
  ],
);
