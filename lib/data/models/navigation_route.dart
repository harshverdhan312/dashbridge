import 'package:latlong2/latlong.dart';

class NavigationStep {
  const NavigationStep({
    required this.instruction,
    required this.streetName,
    required this.maneuverType,
    required this.maneuverModifier,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.location,
  });

  final String instruction;
  final String streetName;
  final String maneuverType;
  final String maneuverModifier;
  final double distanceMeters;
  final double durationSeconds;
  final LatLng location;
}

class NavigationRoute {
  const NavigationRoute({
    required this.polyline,
    required this.steps,
    required this.totalDistanceMeters,
    required this.totalDurationSeconds,
    required this.cachedAtMs,
  });

  final List<LatLng> polyline;
  final List<NavigationStep> steps;
  final double totalDistanceMeters;
  final double totalDurationSeconds;
  final int cachedAtMs;
}
