import 'package:latlong2/latlong.dart';
import 'package:smart_connect/data/models/navigation_destination.dart';
import 'package:smart_connect/data/models/navigation_route.dart';

enum NavSessionStatus {
  idle('idle'),
  routing('routing'),
  navigating('navigating'),
  paused('paused'),
  rerouting('rerouting'),
  arrived('arrived'),
  stopped('stopped'),
  error('error');

  const NavSessionStatus(this.wireValue);
  final String wireValue;

  static NavSessionStatus fromWire(String? value) {
    return NavSessionStatus.values.firstWhere(
      (s) => s.wireValue == value,
      orElse: () => NavSessionStatus.idle,
    );
  }

  bool get isActive =>
      this == NavSessionStatus.routing ||
      this == NavSessionStatus.navigating ||
      this == NavSessionStatus.paused ||
      this == NavSessionStatus.rerouting ||
      this == NavSessionStatus.arrived;
}

class NavigationSession {
  const NavigationSession({
    required this.sessionId,
    required this.destination,
    this.status = NavSessionStatus.idle,
    this.route,
    this.currentStepIndex = 0,
    this.remainingMeters,
    this.etaSeconds,
    this.currentManeuver,
    this.distanceToNextTurnMeters,
    this.currentSpeedKmh = 0.0,
    this.currentLocation,
    this.currentBearing = 0.0,
    this.isOfflineMode = false,
    this.errorMessage,
    required this.startedAtMs,
  });

  final String sessionId;
  final NavigationDestination destination;
  final NavSessionStatus status;
  final NavigationRoute? route;
  final int currentStepIndex;
  final double? remainingMeters;
  final int? etaSeconds;
  final String? currentManeuver;
  final double? distanceToNextTurnMeters;
  final double currentSpeedKmh;
  final LatLng? currentLocation;
  final double currentBearing;
  final bool isOfflineMode;
  final String? errorMessage;
  final int startedAtMs;

  NavigationStep? get currentStep {
    final activeRoute = route;
    if (activeRoute == null || activeRoute.steps.isEmpty) return null;
    final idx = currentStepIndex.clamp(0, activeRoute.steps.length - 1);
    return activeRoute.steps[idx];
  }

  NavigationSession copyWith({
    NavSessionStatus? status,
    NavigationRoute? route,
    int? currentStepIndex,
    double? remainingMeters,
    int? etaSeconds,
    String? currentManeuver,
    double? distanceToNextTurnMeters,
    double? currentSpeedKmh,
    LatLng? currentLocation,
    double? currentBearing,
    bool? isOfflineMode,
    String? errorMessage,
    bool clearError = false,
  }) {
    return NavigationSession(
      sessionId: sessionId,
      destination: destination,
      status: status ?? this.status,
      route: route ?? this.route,
      currentStepIndex: currentStepIndex ?? this.currentStepIndex,
      remainingMeters: remainingMeters ?? this.remainingMeters,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      currentManeuver: currentManeuver ?? this.currentManeuver,
      distanceToNextTurnMeters:
          distanceToNextTurnMeters ?? this.distanceToNextTurnMeters,
      currentSpeedKmh: currentSpeedKmh ?? this.currentSpeedKmh,
      currentLocation: currentLocation ?? this.currentLocation,
      currentBearing: currentBearing ?? this.currentBearing,
      isOfflineMode: isOfflineMode ?? this.isOfflineMode,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      startedAtMs: startedAtMs,
    );
  }
}
