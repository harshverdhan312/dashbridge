import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_connect/core/enums/connection_state.dart';
import 'package:smart_connect/data/models/navigation_session.dart';
import 'package:smart_connect/presentation/secondary/mappls_map_widget.dart';
import 'package:smart_connect/presentation/secondary/vehicle_overlays.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/navigation_provider.dart';

class FullNavigationScreen extends ConsumerStatefulWidget {
  const FullNavigationScreen({super.key});

  @override
  ConsumerState<FullNavigationScreen> createState() =>
      _FullNavigationScreenState();
}

class _FullNavigationScreenState extends ConsumerState<FullNavigationScreen> {
  bool _followUser = true;

  @override
  Widget build(BuildContext context) {
    final navState = ref.watch(navigationProvider);
    final bleConn = ref.watch(bleConnectionProvider);
    final session = navState.session;

    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Navigation')),
        body: const Center(child: Text('No active navigation session.')),
      );
    }

    final destPoint = LatLng(
      session.destination.latitude,
      session.destination.longitude,
    );
    final userPoint = session.currentLocation ??
        (navState.lastLocation != null
            ? LatLng(
                navState.lastLocation!.latitude,
                navState.lastLocation!.longitude,
              )
            : null);

    final focusPoint = userPoint ?? destPoint;
    final routePoints = session.route?.polyline ??
        (userPoint != null ? <LatLng>[userPoint, destPoint] : <LatLng>[destPoint]);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          MapplsNativeMapView(
            initialCenter: focusPoint,
            initialZoom: userPoint != null ? 16.2 : 13.5,
            polyline: routePoints,
            destination: destPoint,
            destinationName: session.destination.name,
            userLocation: userPoint,
            bearing: session.currentBearing,
            followUser: _followUser,
            onUserPan: () {
              if (_followUser && mounted) {
                setState(() => _followUser = false);
              }
            },
          ),

          // Top Maneuver HUD
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ManeuverHudCard(
                    session: session,
                    bleState: bleConn.state,
                    hasInternet: navState.connectivity.hasValidatedInternet,
                  ),
                  if (!navState.hasLocationPermission ||
                      !navState.connectivity.isGpsEnabled) ...[
                    const SizedBox(height: 8),
                    _GpsActionBanner(
                      hasPermission: navState.hasLocationPermission,
                      isGpsEnabled: navState.connectivity.isGpsEnabled,
                      onGrantPerm: () => ref
                          .read(navigationProvider.notifier)
                          .requestLocationPermission(),
                      onOpenGps: () => ref
                          .read(navigationBridgeProvider)
                          .openLocationSettings(),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Recenter FAB when user panned map
          if (!_followUser)
            Positioned(
              right: 16,
              bottom: 136,
              child: FloatingActionButton.extended(
                backgroundColor: const Color(0xFF12161F),
                foregroundColor: const Color(0xFF40C4FF),
                onPressed: () {
                  setState(() => _followUser = true);
                },
                icon: const Icon(Icons.my_location),
                label: const Text('Recenter'),
              ),
            ),

          // Bottom Telemetry & Controls Bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BottomTelemetryBar(
              session: session,
              onSimulateStep: () =>
                  ref.read(navigationProvider.notifier).simulateRouteStep(),
              onTogglePause: () =>
                  ref.read(navigationProvider.notifier).togglePauseNavigation(),
              onStop: () =>
                  ref.read(navigationProvider.notifier).stopNavigation(),
            ),
          ),
          const VehicleGlobalOverlays(),
        ],
      ),
    );
  }
}

class _ManeuverHudCard extends StatelessWidget {
  const _ManeuverHudCard({
    required this.session,
    required this.bleState,
    required this.hasInternet,
  });

  final NavigationSession session;
  final BleConnectionState bleState;
  final bool hasInternet;

  IconData _maneuverIcon(String? type, String? modifier) {
    if (type == 'arrive') return Icons.flag;
    if (type == 'roundabout' || type == 'rotary') return Icons.roundabout_right;
    if (modifier != null) {
      if (modifier.contains('left')) return Icons.turn_left;
      if (modifier.contains('right')) return Icons.turn_right;
      if (modifier.contains('uturn')) return Icons.u_turn_left;
    }
    return Icons.straight;
  }

  String _formatDistance(double? meters) {
    if (meters == null) return '--';
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000.0).toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    final step = session.currentStep;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xEE0D121B),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: session.status == NavSessionStatus.error
              ? const Color(0xFFFF5252)
              : const Color(0xFF00E676),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFF00E676).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  _maneuverIcon(step?.maneuverType, step?.maneuverModifier),
                  color: const Color(0xFF00E676),
                  size: 40,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _formatDistance(session.distanceToNextTurnMeters),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      session.errorMessage ??
                          session.currentManeuver ??
                          session.destination.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: session.errorMessage != null
                            ? const Color(0xFFFF5252)
                            : const Color(0xFFE0E6ED),
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _MiniStatusPill(
                label: 'BLE ${bleState.wireValue.toUpperCase()}',
                color: bleState == BleConnectionState.connected
                    ? const Color(0xFF00E676)
                    : const Color(0xFFFFAB00),
              ),
              const SizedBox(width: 8),
              _MiniStatusPill(
                label: (hasInternet && !session.isOfflineMode)
                    ? 'ONLINE ROUTE'
                    : 'OFFLINE CACHED',
                color: (hasInternet && !session.isOfflineMode)
                    ? const Color(0xFF40C4FF)
                    : const Color(0xFFFFAB00),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStatusPill extends StatelessWidget {
  const _MiniStatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _GpsActionBanner extends StatelessWidget {
  const _GpsActionBanner({
    required this.hasPermission,
    required this.isGpsEnabled,
    required this.onGrantPerm,
    required this.onOpenGps,
  });

  final bool hasPermission;
  final bool isGpsEnabled;
  final VoidCallback onGrantPerm;
  final VoidCallback onOpenGps;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xEE2B1C0B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFAB00)),
      ),
      child: Row(
        children: [
          const Icon(Icons.gps_off, color: Color(0xFFFFAB00)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              !hasPermission
                  ? 'Grant Location permission to start GPS guidance.'
                  : 'Device GPS is disabled. Turn on Location.',
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: !hasPermission ? onGrantPerm : onOpenGps,
            child: Text(!hasPermission ? 'Grant' : 'Enable GPS'),
          ),
        ],
      ),
    );
  }
}

class _BottomTelemetryBar extends StatelessWidget {
  const _BottomTelemetryBar({
    required this.session,
    required this.onSimulateStep,
    required this.onTogglePause,
    required this.onStop,
  });

  final NavigationSession session;
  final VoidCallback onSimulateStep;
  final VoidCallback onTogglePause;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final etaText = session.etaSeconds != null
        ? '${(session.etaSeconds! / 60).ceil()} min'
        : '--';
    final remText = session.remainingMeters != null
        ? '${(session.remainingMeters! / 1000.0).toStringAsFixed(1)} km'
        : '--';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: const BoxDecoration(
        color: Color(0xF00D121B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _MetricBlock(label: 'ETA', value: etaText, color: const Color(0xFF00E676)),
                _MetricBlock(label: 'REMAINING', value: remText, color: Colors.white),
                _MetricBlock(
                  label: 'SPEED',
                  value: '${session.currentSpeedKmh.toStringAsFixed(0)} km/h',
                  color: const Color(0xFF40C4FF),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (session.route != null)
                  OutlinedButton(
                    onPressed: onSimulateStep,
                    child: const Text('Sim Step'),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onTogglePause,
                    icon: Icon(
                      session.status == NavSessionStatus.paused
                          ? Icons.play_arrow
                          : Icons.pause,
                    ),
                    label: Text(
                      session.status == NavSessionStatus.paused
                          ? 'Resume'
                          : 'Pause',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF5252),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: onStop,
                    icon: const Icon(Icons.close),
                    label: const Text('End'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricBlock extends StatelessWidget {
  const _MetricBlock({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF78909C),
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
