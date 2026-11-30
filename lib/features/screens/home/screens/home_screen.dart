import 'dart:developer' as developer;
import 'package:commsly/themes/app_palette.dart';

import 'package:commsly/core/network/server/hosted_server_provider.dart';
import 'package:commsly/core/network/discovery/discovery_provider.dart';
import 'package:commsly/core/network/models/nearby_server.dart';
import 'package:commsly/core/network/server/server_controller.dart';
import 'package:commsly/core/router/routeNames.dart';
import 'package:commsly/core/utils/local_network_permission.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:commsly/themes/app_colors.dart';
import 'package:commsly/core/network/rooms_provider.dart';
import 'package:commsly/core/widgets/commsly_header.dart';
import 'package:commsly/features/screens/home/widgets/getting_started_card.dart';
import 'package:commsly/features/screens/home/widgets/home_server_section.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const double _radius = 20;

  bool _isRefreshing = false;
  bool _localNetworkReady = false;
  bool _checkingLocalNetwork = true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prepareLocalNetwork();
    });
  }

  // LOCAL NETWORK PERMISSION

  Future<void> _prepareLocalNetwork() async {
    if (!mounted) return;

    setState(() {
      _checkingLocalNetwork = true;
    });

    try {
      final granted = await requestCommslyLocalNetworkPermission();

      if (!mounted) return;

      developer.log('Commsly local network permission: $granted');

      setState(() {
        _localNetworkReady = granted;
        _checkingLocalNetwork = false;
      });
    } catch (error, stackTrace) {
      developer.log(
        'Local network permission error',
        error: error,
        stackTrace: stackTrace,
      );

      if (!mounted) return;

      setState(() {
        _localNetworkReady = false;
        _checkingLocalNetwork = false;
      });
    }
  }

  // REFRESH NEARBY SERVERS

  Future<void> _refreshServers() async {
    if (_isRefreshing || _checkingLocalNetwork) return;

    if (!_localNetworkReady) {
      await _prepareLocalNetwork();

      if (!mounted || !_localNetworkReady) return;
    }

    setState(() {
      _isRefreshing = true;
    });

    try {
      final discovery = ref.read(commslyDiscoveryProvider);

      await discovery.stopDiscovery();
      await discovery.startDiscovery();
    } catch (error, stackTrace) {
      developer.log(
        'Server refresh error',
        error: error,
        stackTrace: stackTrace,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not refresh nearby servers.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final serverState = ref.watch(serverControllerProvider);
    final hostedName = ref.watch(hostedServerNameProvider);

    final hasHostedServer = serverState.isRunning && hostedName != null;
    final onServer = ref.watch(isOnServerProvider);

    // Do not start discovery until permission handling is complete.
    final nearbyServers = _localNetworkReady
        ? ref.watch(nearbyServersProvider)
        : null;

    return Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refreshServers,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                // Bottom space keeps content clear of the floating nav bar.
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  bottomNavInset(context),
                ),
                sliver: SliverList(
                  // On a server, Home is about your rooms. Otherwise it
                  // helps you start or find one.
                  delegate: SliverChildListDelegate(
                    onServer
                        ? const [
                            CommslyHeader(),
                            SizedBox(height: 24),
                            HomeServerSection(),
                          ]
                        : [
                            const CommslyHeader(),

                            const SizedBox(height: 24),

                            _buildBanner(),

                            const SizedBox(height: 10),

                            _buildActions(context),

                            const SizedBox(height: 20),

                            const GettingStartedCard(),

                            _buildSectionHeader(
                              icon: Icons.wifi_rounded,
                              title: 'Nearby Servers',
                              action: 'Refresh',
                              actionIcon: Icons.refresh_rounded,
                              onAction: _refreshServers,
                            ),

                            const SizedBox(height: 8),

                            if (hasHostedServer)
                              _buildMyServerCard(context, hostedName),

                            // DISCOVERY STATES
                            if (_checkingLocalNetwork)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 30),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            else if (!_localNetworkReady)
                              _buildPermissionDeniedCard()
                            else
                              nearbyServers!.when(
                                data: (servers) {
                                  final remote = servers
                                      .where(
                                        (server) =>
                                            !(hasHostedServer &&
                                                server.name == hostedName),
                                      )
                                      .toList();

                                  if (remote.isEmpty) {
                                    return hasHostedServer
                                        ? const SizedBox.shrink()
                                        : _buildEmptyNearbyServer();
                                  }

                                  return Column(
                                    children: remote
                                        .map(
                                          (server) => _buildNearbyServerCard(
                                            context,
                                            server,
                                          ),
                                        )
                                        .toList(),
                                  );
                                },
                                loading: () => hasHostedServer
                                    ? const SizedBox.shrink()
                                    : const Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 24,
                                        ),
                                        child: Center(
                                          child: CircularProgressIndicator(),
                                        ),
                                      ),
                                error: (error, stack) {
                                  developer.log(
                                    'Nearby server discovery error',
                                    error: error,
                                    stackTrace: stack,
                                  );

                                  return hasHostedServer
                                      ? const SizedBox.shrink()
                                      : _buildEmptyNearbyServer();
                                },
                              ),

                            const SizedBox(height: 14),

                            _buildSectionHeader(
                              icon: Icons.history_rounded,
                              title: 'Recent Activity',
                              action: 'See All',
                              actionIcon: Icons.chevron_right_rounded,
                              onAction: () {
                                // Open activity history when implemented.
                              },
                            ),

                            const SizedBox(height: 8),

                            _buildNoRecentActivity(),
                          ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // PERMISSION DENIED CARD

  Widget _buildPermissionDeniedCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(_radius),
        border: Border.all(color: context.colors.softBlue),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.035),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.colors.softBlue,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(
              Icons.wifi_lock_rounded,
              size: 32,
              color: AppColors.primary,
            ),
          ),

          const SizedBox(height: 16),

          Text(
            'Local Network Access Required',
            textAlign: TextAlign.center,
            style: AppTextStyling.bodyLarge.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 8),

          Text(
            'Commsly needs permission to discover other '
            'Commsly servers on your local Wi-Fi or hotspot.',
            textAlign: TextAlign.center,
            style: AppTextStyling.bodySmall.copyWith(
              color: context.colors.textSecondary,
              height: 1.6,
            ),
          ),

          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _prepareLocalNetwork,
              icon: const Icon(Icons.wifi_rounded),
              label: const Text('Allow Local Network Access'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // NEARBY SERVER CARD

  Widget _buildNearbyServerCard(BuildContext context, DiscoveredServer server) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => context.push(Routenames.joinServer),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: context.colors.softBlue,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.groups_rounded,
                    color: AppColors.primary,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        server.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyling.labelLarge.copyWith(
                          color: context.colors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),

                      const SizedBox(height: 4),

                      Text(
                        '${server.address}:${server.port}',
                        style: AppTextStyling.bodySmall.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),

                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // MY SERVER

  Widget _buildMyServerCard(BuildContext context, String serverName) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          context.go('/connected/server-dashboard');
        },
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.colors.softBlue),
            boxShadow: [
              BoxShadow(
                color: AppColors.navy.withValues(alpha: 0.04),
                blurRadius: 15,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.colors.softBlue,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.dns_rounded,
                  color: AppColors.primary,
                  size: 28,
                ),
              ),

              const SizedBox(width: 14),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      serverName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyling.labelLarge.copyWith(
                        fontSize: 15,
                        color: context.colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Color(0xFF12BA82),
                            shape: BoxShape.circle,
                          ),
                        ),

                        const SizedBox(width: 6),

                        Text(
                          'Running',
                          style: AppTextStyling.bodySmall.copyWith(
                            color: const Color(0xFF12BA82),
                            fontWeight: FontWeight.w700,
                          ),
                        ),

                        const SizedBox(width: 8),

                        Text(
                          '• My Server',
                          style: AppTextStyling.bodySmall.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 8),

              const Icon(
                Icons.arrow_forward_ios_rounded,
                color: AppColors.primary,
                size: 17,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // HERO BANNER

  Widget _buildBanner() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Image.asset(
        'assets/images/banner.png',
        width: double.infinity,
        fit: BoxFit.fitWidth,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            height: 175,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: AppColors.heroGradient,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Text(
              'Connect. Coordinate.\nStay in Sync.',
              textAlign: TextAlign.center,
              style: AppTextStyling.headlineLarge.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          );
        },
      ),
    );
  }

  // PRIMARY ACTIONS

  Widget _buildActions(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Side by side only on wide screens: on phones the two cards are
        // too narrow and their titles get cut off.
        final isCompact = constraints.maxWidth < 560;

        final createButton = _buildButton(
          'Start a server',
          'Your phone becomes the hub',
          () {
            final current = ref.read(serverControllerProvider);

            if (current.isRunning) {
              context.go('/connected/server-dashboard');
              return;
            }

            if (current.isBusy) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Server is starting or stopping.'),
                ),
              );
              return;
            }

            context.push('${Routenames.homescreen}/create-server');
          },
          icon: Icons.add,
          gradient: AppColors.primaryGradient,
        );

        final joinButton = _buildButton(
          'Join a server',
          'Find one on this Wi-Fi',
          () {
            final current = ref.read(serverControllerProvider);

            if (current.isRunning) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'End your current server before joining another.',
                  ),
                ),
              );
              return;
            }

            if (current.isBusy) return;

            context.push(Routenames.joinServer);
          },
          icon: Icons.qr_code_scanner_sharp,
          gradient: AppColors.whiteGradient,
          textColor: context.colors.textPrimary,
        );

        if (isCompact) {
          return Column(
            children: [createButton, const SizedBox(height: 12), joinButton],
          );
        }

        return Row(
          children: [
            Expanded(child: createButton),
            const SizedBox(width: 12),
            Expanded(child: joinButton),
          ],
        );
      },
    );
  }

  Widget _buildButton(
    String title,
    String subtitle,
    VoidCallback onClick, {
    IconData icon = Icons.add,
    Gradient gradient = AppColors.primaryGradient,
    Color iconColor = AppColors.primary,
    Color? iconBackgroundColor,
    Color textColor = Colors.white,
  }) {
    final isSecondary = gradient == AppColors.whiteGradient;
    final iconBg = iconBackgroundColor ?? context.colors.surface;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onClick,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            // The secondary card is a flat tint so it adapts to dark mode.
            gradient: isSecondary ? null : gradient,
            color: isSecondary ? context.colors.softBlue : null,
            borderRadius: BorderRadius.circular(16),
            border: isSecondary
                ? Border.all(color: context.colors.border)
                : null,
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(
                  alpha: isSecondary ? 0.05 : 0.15,
                ),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: iconBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: iconColor, size: 20),
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyling.labelLarge.copyWith(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 2),

                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyling.bodySmall.copyWith(
                          color: textColor.withValues(alpha: 0.75),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),

                Icon(
                  Icons.arrow_forward_ios_sharp,
                  color: isSecondary ? AppColors.primary : Colors.white,
                  size: 14,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // SECTION HEADER

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    required String action,
    required IconData actionIcon,
    required VoidCallback onAction,
  }) {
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

        Expanded(
          child: Text(
            title,
            style: AppTextStyling.headlineMedium.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
        ),

        TextButton.icon(
          onPressed: onAction,
          iconAlignment: IconAlignment.end,
          icon: Icon(actionIcon, size: 18),
          label: Text(action),
          style: TextButton.styleFrom(
            foregroundColor: context.colors.textSecondary,
            textStyle: AppTextStyling.labelMedium,
            padding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  // NEARBY SERVERS EMPTY STATE

  Widget _buildEmptyNearbyServer() {
    return _buildEmptyCard(
      icon: Icons.wifi_find_rounded,
      title: 'No nearby servers found',
      description:
          'Connect to the same Wi-Fi or hotspot as your team '
          'to discover available Commsly servers.',
    );
  }

  // RECENT ACTIVITY EMPTY STATE

  Widget _buildNoRecentActivity() {
    return _buildEmptyCard(
      icon: Icons.history_rounded,
      title: 'No Recent Activity',
      description:
          'Your server and room activity will appear here once '
          'you create or join a server.',
      iconColor: context.colors.textSecondary,
    );
  }

  // REUSABLE EMPTY CARD

  Widget _buildEmptyCard({
    required IconData icon,
    required String title,
    required String description,
    Color iconColor = AppColors.primary,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(_radius),
        border: Border.all(color: context.colors.softBlue),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.035),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.colors.softBlue,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(icon, size: 32, color: iconColor),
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
            description,
            textAlign: TextAlign.center,
            style: AppTextStyling.bodySmall.copyWith(
              color: context.colors.textSecondary,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
