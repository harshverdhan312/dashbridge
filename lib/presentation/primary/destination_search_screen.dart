import 'dart:async';

import 'package:flutter/material.dart' hide NavigationDestination;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_connect/data/models/navigation_destination.dart';
import 'package:smart_connect/data/models/navigation_session.dart';
import 'package:smart_connect/domain/navigation/routing_service.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/navigation_provider.dart';

class DestinationSearchScreen extends ConsumerStatefulWidget {
  const DestinationSearchScreen({super.key});

  @override
  ConsumerState<DestinationSearchScreen> createState() =>
      _DestinationSearchScreenState();
}

class _DestinationSearchScreenState
    extends ConsumerState<DestinationSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final notifier = ref.read(navigationProvider.notifier);
      await notifier.refreshPrimaryLocation();
      if (!ref.read(navigationProvider).hasLocationPermission) {
        await notifier.requestLocationPermission();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        ref.read(navigationProvider.notifier).searchDestinations(value);
      }
    });
  }

  Future<void> _startNavigation(NavigationDestination dest) async {
    final bleConn = ref.read(bleConnectionProvider);
    if (!bleConn.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Connect & authenticate with the Secondary display over BLE first.',
          ),
        ),
      );
      return;
    }

    final sent = await ref
        .read(navigationProvider.notifier)
        .startNavigationFromPrimary(dest);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sent
                ? 'Sent "${dest.name}" to Secondary display!'
                : 'Failed to send navigation command over BLE.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final navState = ref.watch(navigationProvider);
    final bleConn = ref.watch(bleConnectionProvider);
    final activeSession = navState.session;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text('Destination Search (Primary)'),
        actions: [
          IconButton(
            tooltip: 'Open Hotspot Settings',
            icon: const Icon(Icons.wifi_tethering),
            onPressed: () =>
                ref.read(navigationBridgeProvider).openHotspotSettings(),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _HotspotAndBleBanner(
              isBleConnected: bleConn.isAuthenticated,
              peerName: bleConn.peerName,
              onOpenHotspot: () =>
                  ref.read(navigationBridgeProvider).openHotspotSettings(),
            ),
            const SizedBox(height: 8),
            _NearbySearchStatusRow(
              hasLocationPermission: navState.hasLocationPermission,
              hasLocationFix: navState.lastLocation != null,
              onEnableLocation: () => ref
                  .read(navigationProvider.notifier)
                  .requestLocationPermission(),
              onRefreshLocation: () => ref
                  .read(navigationProvider.notifier)
                  .refreshPrimaryLocation(),
            ),
            if (activeSession != null && activeSession.status.isActive) ...[
              const SizedBox(height: 12),
              _ActiveRemoteNavCard(
                session: activeSession,
                onTogglePause: () =>
                    ref.read(navigationProvider.notifier).togglePauseNavigation(),
                onStop: () =>
                    ref.read(navigationProvider.notifier).stopNavigation(),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _searchController,
              onChanged: _onQueryChanged,
              onSubmitted: (v) =>
                  ref.read(navigationProvider.notifier).searchDestinations(v),
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search destination (e.g., PSIT Kanpur)',
                prefixIcon: const Icon(Icons.search, color: Color(0xFF00E676)),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_searchController.text.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(navigationProvider.notifier)
                              .searchDestinations('');
                          setState(() {});
                        },
                      ),
                    IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: () => ref
                          .read(navigationProvider.notifier)
                          .searchDestinations(_searchController.text),
                    ),
                  ],
                ),
                filled: true,
                fillColor: const Color(0xFF12161F),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (navState.isSearching)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (navState.searchError != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF2B1215),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFF5252)),
                ),
                child: Text(
                  navState.searchError!,
                  style: const TextStyle(color: Colors.white),
                ),
              )
            else if (navState.searchResults.isNotEmpty) ...[
              const Text(
                'SEARCH RESULTS',
                style: TextStyle(
                  color: Color(0xFF00E676),
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              for (final dest in navState.searchResults)
                _DestinationTile(
                  destination: dest,
                  userLat: navState.lastLocation?.latitude,
                  userLng: navState.lastLocation?.longitude,
                  onStart: () => _startNavigation(dest),
                ),
            ],
            if (navState.recentDestinations.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text(
                'RECENT DESTINATIONS',
                style: TextStyle(
                  color: Color(0xFFB0BEC5),
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              for (final recent in navState.recentDestinations)
                _DestinationTile(
                  destination: recent,
                  isRecent: true,
                  onStart: () => _startNavigation(recent),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HotspotAndBleBanner extends StatelessWidget {
  const _HotspotAndBleBanner({
    required this.isBleConnected,
    required this.peerName,
    required this.onOpenHotspot,
  });

  final bool isBleConnected;
  final String? peerName;
  final VoidCallback onOpenHotspot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF12161F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isBleConnected
              ? const Color(0xFF00E676).withValues(alpha: 0.45)
              : const Color(0xFFFFAB00),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isBleConnected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
            color: isBleConnected
                ? const Color(0xFF00E676)
                : const Color(0xFFFFAB00),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isBleConnected
                  ? 'Connected to ${peerName ?? "Secondary"}. Ensure Hotspot is ON for Secondary map/routing.'
                  : 'Not connected to Secondary over BLE.',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
          TextButton.icon(
            onPressed: onOpenHotspot,
            icon: const Icon(Icons.wifi_tethering, size: 18),
            label: const Text('Hotspot'),
          ),
        ],
      ),
    );
  }
}

class _ActiveRemoteNavCard extends StatelessWidget {
  const _ActiveRemoteNavCard({
    required this.session,
    required this.onTogglePause,
    required this.onStop,
  });

  final NavigationSession session;
  final VoidCallback onTogglePause;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final remKm = session.remainingMeters != null
        ? '${(session.remainingMeters! / 1000.0).toStringAsFixed(1)} km'
        : '--';
    final etaMin = session.etaSeconds != null
        ? '${(session.etaSeconds! / 60).ceil()} min'
        : '--';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1D17),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF00E676)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.navigation, color: Color(0xFF00E676)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Navigating: ${session.destination.name}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                session.status.wireValue.toUpperCase(),
                style: const TextStyle(
                  color: Color(0xFF00E676),
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            session.currentManeuver ?? 'Awaiting telemetry from Secondary...',
            style: const TextStyle(color: Color(0xFFB0BEC5), fontSize: 13),
          ),
          const SizedBox(height: 8),
          Text(
            'ETA: $etaMin  •  Remaining: $remKm  •  Speed: ${session.currentSpeedKmh.toStringAsFixed(0)} km/h',
            style: const TextStyle(
              color: Colors.white,
              fontFamily: 'monospace',
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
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
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFF5252),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: onStop,
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop Nav'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NearbySearchStatusRow extends StatelessWidget {
  const _NearbySearchStatusRow({
    required this.hasLocationPermission,
    required this.hasLocationFix,
    required this.onEnableLocation,
    required this.onRefreshLocation,
  });

  final bool hasLocationPermission;
  final bool hasLocationFix;
  final VoidCallback onEnableLocation;
  final VoidCallback onRefreshLocation;

  @override
  Widget build(BuildContext context) {
    final active = hasLocationPermission && hasLocationFix;
    final color = active ? const Color(0xFF40C4FF) : const Color(0xFFFFAB00);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF12161F),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            active ? Icons.my_location : Icons.location_searching,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              !hasLocationPermission
                  ? 'Location permission needed to prioritize places near you.'
                  : hasLocationFix
                      ? 'Nearby search active (sorted by distance from your GPS)'
                      : 'Location permission granted — tap Refresh if GPS is warming up.',
              style: const TextStyle(color: Color(0xFFB0BEC5), fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: !hasLocationPermission
                ? onEnableLocation
                : onRefreshLocation,
            child: Text(!hasLocationPermission ? 'Enable' : 'Refresh'),
          ),
        ],
      ),
    );
  }
}

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.destination,
    required this.onStart,
    this.userLat,
    this.userLng,
    this.isRecent = false,
  });

  final NavigationDestination destination;
  final VoidCallback onStart;
  final double? userLat;
  final double? userLng;
  final bool isRecent;

  String? _distanceLabel() {
    if (userLat == null ||
        userLng == null ||
        (destination.latitude == 0.0 && destination.longitude == 0.0)) {
      return null;
    }
    final meters = RoutingService.distanceMeters(
      LatLng(userLat!, userLng!),
      LatLng(destination.latitude, destination.longitude),
    );
    if (meters < 1000) return '${meters.round()} m away';
    return '${(meters / 1000.0).toStringAsFixed(1)} km away';
  }

  @override
  Widget build(BuildContext context) {
    final distLabel = _distanceLabel();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF12161F),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            isRecent ? Icons.history : Icons.place,
            color: const Color(0xFF40C4FF),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  destination.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  destination.formattedAddress,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFB0BEC5),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  (destination.latitude == 0.0 && destination.longitude == 0.0)
                      ? 'Mappls eLoc: ${destination.placeId?.replaceFirst('mappls:', '') ?? destination.destinationId}'
                      : distLabel != null
                          ? '$distLabel  •  ${destination.latitude.toStringAsFixed(4)}, ${destination.longitude.toStringAsFixed(4)}'
                          : '${destination.latitude.toStringAsFixed(5)}, ${destination.longitude.toStringAsFixed(5)}',
                  style: TextStyle(
                    color: distLabel != null
                        ? const Color(0xFF00E676)
                        : const Color(0xFF78909C),
                    fontFamily: 'monospace',
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00E676),
              foregroundColor: Colors.black,
            ),
            onPressed: onStart,
            icon: const Icon(Icons.navigation, size: 18),
            label: const Text('Start'),
          ),
        ],
      ),
    );
  }
}
