import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/data/models/communication_message.dart';
import 'package:smart_connect/data/models/navigation_destination.dart';
import 'package:smart_connect/data/models/navigation_route.dart';
import 'package:smart_connect/data/models/navigation_session.dart';
import 'package:smart_connect/data/platform_bridges/navigation_bridge.dart';
import 'package:smart_connect/data/storage/destination_dao.dart';
import 'package:smart_connect/domain/navigation/destination_search_service.dart';
import 'package:smart_connect/domain/navigation/routing_service.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:uuid/uuid.dart';

final navigationBridgeProvider =
    Provider<NavigationBridge>((ref) => NavigationBridge());
final destinationDaoProvider =
    Provider<DestinationDao>((ref) => DestinationDao());
final destinationSearchServiceProvider = Provider<DestinationSearchProvider>(
  (ref) => MapplsDestinationSearchService(
    bridge: ref.read(navigationBridgeProvider),
  ),
);
final routingServiceProvider = Provider<RoutingService>(
  (ref) => RoutingService(
    destinationDao: ref.read(destinationDaoProvider),
    navigationBridge: ref.read(navigationBridgeProvider),
  ),
);

class NavigationState {
  const NavigationState({
    this.session,
    this.searchResults = const <NavigationDestination>[],
    this.recentDestinations = const <NavigationDestination>[],
    this.isSearching = false,
    this.searchError,
    this.hasLocationPermission = false,
    this.connectivity = const ConnectivityStatus(),
    this.lastLocation,
  });

  final NavigationSession? session;
  final List<NavigationDestination> searchResults;
  final List<NavigationDestination> recentDestinations;
  final bool isSearching;
  final String? searchError;
  final bool hasLocationPermission;
  final ConnectivityStatus connectivity;
  final LocationFix? lastLocation;

  NavigationState copyWith({
    NavigationSession? session,
    bool clearSession = false,
    List<NavigationDestination>? searchResults,
    List<NavigationDestination>? recentDestinations,
    bool? isSearching,
    String? searchError,
    bool clearSearchError = false,
    bool? hasLocationPermission,
    ConnectivityStatus? connectivity,
    LocationFix? lastLocation,
  }) {
    return NavigationState(
      session: clearSession ? null : (session ?? this.session),
      searchResults: searchResults ?? this.searchResults,
      recentDestinations: recentDestinations ?? this.recentDestinations,
      isSearching: isSearching ?? this.isSearching,
      searchError: clearSearchError ? null : (searchError ?? this.searchError),
      hasLocationPermission:
          hasLocationPermission ?? this.hasLocationPermission,
      connectivity: connectivity ?? this.connectivity,
      lastLocation: lastLocation ?? this.lastLocation,
    );
  }
}

class NavigationNotifier extends Notifier<NavigationState> {
  static const _uuid = Uuid();
  StreamSubscription<CommunicationMessage>? _bleSub;
  StreamSubscription<Map<String, dynamic>>? _navSub;
  int _lastBleTelemetryMs = 0;
  int _lastRerouteMs = 0;

  @override
  NavigationState build() {
    final roleState = ref.watch(roleProvider);

    _bleSub?.cancel();
    _bleSub = ref.read(bleMessageBusProvider).stream.listen(_onBleMessage);

    _navSub?.cancel();
    _navSub = ref.read(navigationBridgeProvider).events.listen(_onNativeEvent);

    ref.onDispose(() {
      _bleSub?.cancel();
      _navSub?.cancel();
    });

    if (roleState.isLoaded && roleState.role != DeviceRole.unassigned) {
      Future.microtask(_hydrate);
    }

    return const NavigationState();
  }

  Future<void> _hydrate() async {
    final navBridge = ref.read(navigationBridgeProvider);
    final hasPerm = await navBridge.checkLocationPermission();
    final connStatus = await navBridge.getConnectivityStatus();
    final recent = await ref.read(destinationDaoProvider).getRecentDestinations();
    LocationFix? cachedLoc;
    if (hasPerm) {
      cachedLoc = await navBridge.getCurrentLocation();
    }
    state = state.copyWith(
      hasLocationPermission: hasPerm,
      connectivity: connStatus,
      recentDestinations: recent,
      lastLocation: cachedLoc,
    );
  }

  Future<bool> requestLocationPermission() async {
    final granted =
        await ref.read(navigationBridgeProvider).requestLocationPermission();
    final connStatus =
        await ref.read(navigationBridgeProvider).getConnectivityStatus();
    LocationFix? cachedLoc;
    if (granted) {
      cachedLoc =
          await ref.read(navigationBridgeProvider).getCurrentLocation();
    }
    state = state.copyWith(
      hasLocationPermission: granted,
      connectivity: connStatus,
      lastLocation: cachedLoc,
    );
    return granted;
  }

  Future<void> refreshPrimaryLocation() async {
    final bridge = ref.read(navigationBridgeProvider);
    final hasPerm = await bridge.checkLocationPermission();
    if (!hasPerm) {
      state = state.copyWith(hasLocationPermission: false);
      return;
    }
    final fix = await bridge.getCurrentLocation();
    state = state.copyWith(
      hasLocationPermission: true,
      lastLocation: fix ?? state.lastLocation,
    );
  }

  Future<void> refreshConnectivity() async {
    final conn = await ref.read(navigationBridgeProvider).getConnectivityStatus();
    final hasPerm =
        await ref.read(navigationBridgeProvider).checkLocationPermission();
    state = state.copyWith(
      connectivity: conn,
      hasLocationPermission: hasPerm,
    );
  }

  Future<void> searchDestinations(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      state = state.copyWith(
        searchResults: const <NavigationDestination>[],
        isSearching: false,
        clearSearchError: true,
      );
      return;
    }

    state = state.copyWith(isSearching: true, clearSearchError: true);
    try {
      var loc = state.lastLocation;
      if (loc == null && state.hasLocationPermission) {
        loc = await ref.read(navigationBridgeProvider).getCurrentLocation();
        if (loc != null) {
          state = state.copyWith(lastLocation: loc);
        }
      }
      final results = await ref.read(destinationSearchServiceProvider).search(
            trimmed,
            proximityLat: loc?.latitude,
            proximityLng: loc?.longitude,
          );
      state = state.copyWith(
        searchResults: results,
        isSearching: false,
        clearSearchError: true,
      );
    } catch (e) {
      state = state.copyWith(
        isSearching: false,
        searchError: e.toString(),
      );
    }
  }

  /// Primary Device: resolves MapplsPin if needed, creates session, saves recent destination, sends NAVIGATION_START over BLE.
  Future<bool> startNavigationFromPrimary(NavigationDestination destination) async {
    final resolved = await ref
        .read(destinationSearchServiceProvider)
        .resolveDestination(destination);
    if (!resolved.hasValidCoordinates ||
        (resolved.latitude == 0.0 && resolved.longitude == 0.0)) {
      return false;
    }

    final sessionId = 'nav-${_uuid.v4().substring(0, 8)}';
    final now = DateTime.now().millisecondsSinceEpoch;
    final updatedDest = NavigationDestination(
      destinationId: resolved.destinationId,
      name: resolved.name,
      formattedAddress: resolved.formattedAddress,
      latitude: resolved.latitude,
      longitude: resolved.longitude,
      placeId: resolved.placeId,
      lastUsedAtMs: now,
    );

    await ref.read(destinationDaoProvider).saveRecentDestination(updatedDest);
    final recent = await ref.read(destinationDaoProvider).getRecentDestinations();

    final session = NavigationSession(
      sessionId: sessionId,
      destination: updatedDest,
      status: NavSessionStatus.routing,
      startedAtMs: now,
    );
    state = state.copyWith(session: session, recentDestinations: recent);

    return ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
      type: MessageType.navigationStart,
      payload: <String, dynamic>{
        'sessionId': sessionId,
        'destinationName': updatedDest.name,
        'formattedAddress': updatedDest.formattedAddress,
        'latitude': updatedDest.latitude,
        'longitude': updatedDest.longitude,
        if (updatedDest.placeId != null) 'placeId': updatedDest.placeId,
        'travelMode': 'DRIVING',
      },
      ackRequired: true,
    );
  }

  Future<void> togglePauseNavigation() async {
    final active = state.session;
    if (active == null || !active.status.isActive) return;

    final nextPaused = active.status != NavSessionStatus.paused;
    final nextStatus =
        nextPaused ? NavSessionStatus.paused : NavSessionStatus.navigating;
    state = state.copyWith(session: active.copyWith(status: nextStatus));

    if (ref.read(roleProvider).role == DeviceRole.primary) {
      await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
        type: MessageType.navigationPause,
        payload: <String, dynamic>{
          'sessionId': active.sessionId,
          'paused': nextPaused,
        },
        ackRequired: true,
      );
    } else {
      await _emitBleTelemetry(force: true);
    }
  }

  /// Phase 6 State Reconciliation: applies authoritative navigation state from SYNC_RESPONSE.
  Future<void> applySyncedNavigation(Map<String, dynamic>? navPayload) async {
    if (navPayload == null) {
      if (state.session != null &&
          ref.read(roleProvider).role == DeviceRole.secondary) {
        await stopNavigation(sendOverBle: false);
      }
      return;
    }

    final remoteSessionId = navPayload['sessionId'] as String?;
    final current = state.session;
    if (current != null && current.sessionId == remoteSessionId) {
      return; // Already running the exact synced trip.
    }

    final syntheticMsg = CommunicationMessage(
      version: ProtocolConstants.protocolVersion,
      messageId: 'sync-${DateTime.now().millisecondsSinceEpoch}',
      sequenceNumber: 0,
      type: MessageType.navigationStart,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      sourceRole: DeviceRole.primary,
      ackRequired: false,
      payload: navPayload,
    );
    await _handleRemoteNavigationStart(syntheticMsg);
  }

  Future<void> stopNavigation({bool sendOverBle = true}) async {
    final active = state.session;
    if (active == null) return;

    if (sendOverBle) {
      await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
        type: MessageType.navigationStop,
        payload: <String, dynamic>{
          'sessionId': active.sessionId,
          'reason': 'USER_CANCELLED',
        },
        ackRequired: true,
      );
    }

    if (ref.read(roleProvider).role == DeviceRole.secondary) {
      await ref.read(navigationBridgeProvider).stopLocationTracking();
      await ref.read(navigationBridgeProvider).setKeepScreenOn(false);
    }

    state = state.copyWith(clearSession: true);
  }

  /// Indoor bench-testing helper on Secondary: advances GPS along route steps
  /// so turn-by-turn progression can be verified even when stationary indoors.
  Future<void> simulateRouteStep() async {
    final active = state.session;
    final route = active?.route;
    if (active == null || route == null || route.steps.isEmpty) return;

    final nextIndex = (active.currentStepIndex + 1).clamp(0, route.steps.length - 1);
    final step = route.steps[nextIndex];
    _updateProgressForLocation(
      LatLng(step.location.latitude, step.location.longitude),
      speedMps: 11.1, // ~40 km/h
      bearing: 0.0,
      forceStepIndex: nextIndex,
    );
  }

  void _onBleMessage(CommunicationMessage msg) {
    final role = ref.read(roleProvider).role;
    switch (msg.type) {
      case MessageType.navigationStart:
        if (role == DeviceRole.secondary) {
          _handleRemoteNavigationStart(msg);
        }
        break;
      case MessageType.navigationStop:
        final sessionId = msg.payload['sessionId'] as String?;
        if (state.session != null &&
            (sessionId == null || state.session!.sessionId == sessionId)) {
          stopNavigation(sendOverBle: false);
        }
        break;
      case MessageType.navigationPause:
        final paused = msg.payload['paused'] == true;
        final active = state.session;
        if (active != null && active.status.isActive) {
          state = state.copyWith(
            session: active.copyWith(
              status: paused
                  ? NavSessionStatus.paused
                  : NavSessionStatus.navigating,
            ),
          );
          if (role == DeviceRole.secondary) {
            _emitBleTelemetry(force: true);
          }
        }
        break;
      case MessageType.navigationUpdate:
        if (role == DeviceRole.primary) {
          _handleRemoteNavigationUpdate(msg);
        }
        break;
      default:
        break;
    }
  }

  Future<void> _handleRemoteNavigationStart(CommunicationMessage msg) async {
    final p = msg.payload;
    final sessionId = p['sessionId'] as String?;
    final name = p['destinationName'] as String?;
    final address = (p['formattedAddress'] as String?) ?? (name ?? '');
    final lat = (p['latitude'] as num?)?.toDouble();
    final lng = (p['longitude'] as num?)?.toDouble();

    if (sessionId == null ||
        name == null ||
        lat == null ||
        lng == null ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
        type: MessageType.error,
        payload: <String, dynamic>{
          'refMessageId': msg.messageId,
          'errorCode': 'INVALID_NAVIGATION_PAYLOAD',
          'message': 'Invalid destination coordinates in NAVIGATION_START.',
        },
        ackRequired: false,
      );
      return;
    }

    final dest = NavigationDestination(
      destinationId: (p['placeId'] as String?) ?? sessionId,
      name: name,
      formattedAddress: address,
      latitude: lat,
      longitude: lng,
      placeId: p['placeId'] as String?,
    );

    final initialSession = NavigationSession(
      sessionId: sessionId,
      destination: dest,
      status: NavSessionStatus.routing,
      currentManeuver: 'Calculating route to $name...',
      startedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    state = state.copyWith(session: initialSession);

    final bridge = ref.read(navigationBridgeProvider);
    var hasPerm = await bridge.checkLocationPermission();
    if (!hasPerm) {
      hasPerm = await bridge.requestLocationPermission();
      state = state.copyWith(hasLocationPermission: hasPerm);
    }

    if (!hasPerm) {
      final errSession = initialSession.copyWith(
        status: NavSessionStatus.error,
        errorMessage: 'Location permission is required for GPS navigation.',
      );
      state = state.copyWith(session: errSession);
      await _emitBleTelemetry(force: true);
      return;
    }

    await bridge.setKeepScreenOn(true);
    await bridge.startLocationTracking(dest.name);

    var fix = await bridge.getLastKnownLocation() ?? state.lastLocation;
    if (fix == null) {
      // Wait briefly for first GPS fix if sensor is warming up.
      await Future<void>.delayed(const Duration(seconds: 2));
      fix = await bridge.getLastKnownLocation() ?? state.lastLocation;
    }

    if (fix == null) {
      state = state.copyWith(
        session: initialSession.copyWith(
          status: NavSessionStatus.routing,
          currentManeuver: 'Waiting for GPS fix...',
        ),
      );
      return;
    }

    await _fetchAndActivateRoute(
      origin: LatLng(fix.latitude, fix.longitude),
      session: initialSession.copyWith(
        currentLocation: LatLng(fix.latitude, fix.longitude),
      ),
    );
  }

  Future<void> _fetchAndActivateRoute({
    required LatLng origin,
    required NavigationSession session,
  }) async {
    final routing = ref.read(routingServiceProvider);
    try {
      final route = await routing.calculateRoute(
        sessionId: session.sessionId,
        origin: origin,
        destination: LatLng(
          session.destination.latitude,
          session.destination.longitude,
        ),
        destinationName: session.destination.name,
      );
      _applyRoute(route, session, origin, isOffline: false);
    } catch (e) {
      final cached = await routing.loadCachedRoute(
        session.sessionId,
        destinationName: session.destination.name,
      );
      if (cached != null) {
        _applyRoute(cached, session, origin, isOffline: true);
      } else {
        state = state.copyWith(
          session: session.copyWith(
            status: NavSessionStatus.error,
            errorMessage: 'Route failed: $e (Check Hotspot internet)',
          ),
        );
        await _emitBleTelemetry(force: true);
      }
    }
  }

  void _applyRoute(
    NavigationRoute route,
    NavigationSession session,
    LatLng origin, {
    required bool isOffline,
  }) {
    final firstStep = route.steps.isNotEmpty ? route.steps.first : null;
    final activated = session.copyWith(
      status: NavSessionStatus.navigating,
      route: route,
      currentStepIndex: 0,
      remainingMeters: route.totalDistanceMeters,
      etaSeconds: route.totalDurationSeconds.round(),
      currentManeuver: firstStep?.instruction ?? 'Head to ${session.destination.name}',
      distanceToNextTurnMeters: firstStep?.distanceMeters ?? route.totalDistanceMeters,
      currentLocation: origin,
      isOfflineMode: isOffline,
      clearError: true,
    );
    state = state.copyWith(session: activated);
    _emitBleTelemetry(force: true);
  }

  void _handleRemoteNavigationUpdate(CommunicationMessage msg) {
    final active = state.session;
    if (active == null) return;
    final p = msg.payload;
    if (p['sessionId'] != active.sessionId) return;

    state = state.copyWith(
      session: active.copyWith(
        status: NavSessionStatus.fromWire(p['status'] as String?),
        etaSeconds: (p['etaSeconds'] as num?)?.toInt(),
        remainingMeters: (p['remainingMeters'] as num?)?.toDouble(),
        currentManeuver: p['currentManeuver'] as String?,
        distanceToNextTurnMeters: (p['distanceToNextTurnMeters'] as num?)?.toDouble(),
        currentSpeedKmh: (p['speedKmh'] as num?)?.toDouble(),
        isOfflineMode: p['isOfflineMode'] == true,
        errorMessage: p['errorMessage'] as String?,
      ),
    );
  }

  void _onNativeEvent(Map<String, dynamic> event) {
    final eventType = event['event'] as String?;
    switch (eventType) {
      case 'connectivityStatus':
      case 'gpsStatus':
        final updated = ConnectivityStatus(
          isWifiConnected:
              event['isWifiConnected'] as bool? ?? state.connectivity.isWifiConnected,
          hasValidatedInternet: event['hasValidatedInternet'] as bool? ??
              state.connectivity.hasValidatedInternet,
          isGpsEnabled:
              event['isGpsEnabled'] as bool? ?? state.connectivity.isGpsEnabled,
        );
        state = state.copyWith(connectivity: updated);
        final active = state.session;
        if (active != null && ref.read(roleProvider).role == DeviceRole.secondary) {
          state = state.copyWith(
            session: active.copyWith(isOfflineMode: !updated.hasValidatedInternet),
          );
        }
        break;

      case 'locationUpdate':
        final fix = LocationFix.fromMap(event);
        state = state.copyWith(lastLocation: fix);

        final active = state.session;
        if (active != null &&
            ref.read(roleProvider).role == DeviceRole.secondary) {
          final point = LatLng(fix.latitude, fix.longitude);
          if (active.status == NavSessionStatus.routing && active.route == null) {
            _fetchAndActivateRoute(origin: point, session: active);
          } else if (active.status == NavSessionStatus.navigating) {
            _updateProgressForLocation(
              point,
              speedMps: fix.speedMps,
              bearing: fix.bearing,
            );
          }
        }
        break;
    }
  }

  void _updateProgressForLocation(
    LatLng point, {
    required double speedMps,
    required double bearing,
    int? forceStepIndex,
  }) {
    final active = state.session;
    final route = active?.route;
    if (active == null || route == null) return;

    final destPoint = LatLng(
      active.destination.latitude,
      active.destination.longitude,
    );
    final distToDest = RoutingService.distanceMeters(point, destPoint);

    if (distToDest <= 35.0) {
      state = state.copyWith(
        session: active.copyWith(
          status: NavSessionStatus.arrived,
          currentLocation: point,
          remainingMeters: 0.0,
          etaSeconds: 0,
          distanceToNextTurnMeters: 0.0,
          currentManeuver: 'Arrived at ${active.destination.name}',
          currentSpeedKmh: speedMps * 3.6,
        ),
      );
      _emitBleTelemetry(force: true);
      return;
    }

    var stepIndex = forceStepIndex ?? active.currentStepIndex;
    if (forceStepIndex == null && stepIndex < route.steps.length - 1) {
      final nextStep = route.steps[stepIndex + 1];
      final distToNext = RoutingService.distanceMeters(point, nextStep.location);
      if (distToNext <= 30.0) {
        stepIndex++;
      }
    }

    final activeStep = route.steps[stepIndex.clamp(0, route.steps.length - 1)];
    final nextTarget = (stepIndex + 1 < route.steps.length)
        ? route.steps[stepIndex + 1].location
        : destPoint;
    final distToTurn = RoutingService.distanceMeters(point, nextTarget);

    var remaining = distToTurn;
    for (var i = stepIndex + 1; i < route.steps.length; i++) {
      remaining += route.steps[i].distanceMeters;
    }

    final effectiveSpeedMps = speedMps > 1.5 ? speedMps : 8.3; // ~30 km/h fallback
    final etaSeconds = (remaining / effectiveSpeedMps).round();

    // Off-route detection (> 65 m from polyline while online).
    if (forceStepIndex == null && state.connectivity.hasValidatedInternet) {
      final offRouteDist =
          RoutingService.distanceToPolylineMeters(point, route.polyline);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (offRouteDist > 65.0 && nowMs - _lastRerouteMs > 12000) {
        _lastRerouteMs = nowMs;
        state = state.copyWith(
          session: active.copyWith(
            status: NavSessionStatus.rerouting,
            currentManeuver: 'Rerouting...',
            currentLocation: point,
          ),
        );
        _fetchAndActivateRoute(origin: point, session: active);
        return;
      }
    }

    final computedBearing = bearing > 0.1
        ? bearing
        : RoutingService.computeBearingDegrees(point, nextTarget);

    state = state.copyWith(
      session: active.copyWith(
        status: NavSessionStatus.navigating,
        currentStepIndex: stepIndex,
        remainingMeters: remaining,
        etaSeconds: etaSeconds,
        currentManeuver: activeStep.instruction,
        distanceToNextTurnMeters: distToTurn,
        currentSpeedKmh: speedMps * 3.6,
        currentLocation: point,
        currentBearing: computedBearing,
        isOfflineMode: !state.connectivity.hasValidatedInternet,
      ),
    );
    _emitBleTelemetry(force: false);
  }

  Future<void> _emitBleTelemetry({bool force = false}) async {
    final active = state.session;
    if (active == null) return;
    if (!ref.read(bleConnectionProvider).isAuthenticated) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!force && nowMs - _lastBleTelemetryMs < 5000) return;
    _lastBleTelemetryMs = nowMs;

    await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
      type: MessageType.navigationUpdate,
      payload: <String, dynamic>{
        'sessionId': active.sessionId,
        'status': active.status.wireValue,
        if (active.etaSeconds != null) 'etaSeconds': active.etaSeconds,
        if (active.remainingMeters != null)
          'remainingMeters': active.remainingMeters,
        if (active.currentManeuver != null)
          'currentManeuver': active.currentManeuver,
        if (active.distanceToNextTurnMeters != null)
          'distanceToNextTurnMeters': active.distanceToNextTurnMeters,
        'speedKmh': active.currentSpeedKmh,
        'isOfflineMode': active.isOfflineMode,
        if (active.errorMessage != null) 'errorMessage': active.errorMessage,
      },
      ackRequired: false,
    );
  }
}

final navigationProvider =
    NotifierProvider<NavigationNotifier, NavigationState>(
  NavigationNotifier.new,
);
