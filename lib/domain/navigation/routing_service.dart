import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:smart_connect/data/models/navigation_route.dart';
import 'package:smart_connect/data/platform_bridges/navigation_bridge.dart';
import 'package:smart_connect/data/storage/destination_dao.dart';

class RoutingException implements Exception {
  RoutingException(this.message);
  final String message;

  @override
  String toString() => message;
}

class RoutingService {
  RoutingService({
    http.Client? client,
    DestinationDao? destinationDao,
    NavigationBridge? navigationBridge,
  })  : _client = client ?? http.Client(),
        _destinationDao = destinationDao ?? DestinationDao(),
        _navigationBridge = navigationBridge ?? NavigationBridge();

  final http.Client _client;
  final DestinationDao _destinationDao;
  final NavigationBridge _navigationBridge;

  static const Distance _geoDistance = Distance();

  Future<NavigationRoute> calculateRoute({
    required String sessionId,
    required LatLng origin,
    required LatLng destination,
    required String destinationName,
  }) async {
    try {
      final mapplsMap = await _navigationBridge.mapplsDirections(
        originLat: origin.latitude,
        originLng: origin.longitude,
        destLat: destination.latitude,
        destLng: destination.longitude,
      );
      if (mapplsMap != null) {
        final route = parseMapplsDirectionsMap(
          mapplsMap,
          destinationName: destinationName,
        );
        await _destinationDao.cacheRouteJson(
          sessionId: sessionId,
          routeJson: jsonEncode(<String, dynamic>{
            'provider': 'mappls',
            'data': mapplsMap,
          }),
        );
        return route;
      }
    } catch (_) {
      // Fall back to OSRM if Mappls fails.
    }

    final path =
        '/route/v1/driving/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}';
    final uri = Uri.https(
      'router.project-osrm.org',
      path,
      <String, String>{
        'overview': 'full',
        'geometries': 'geojson',
        'steps': 'true',
      },
    );

    final resp = await _client.get(
      uri,
      headers: const <String, String>{
        'User-Agent': 'DashBridgeVehicleInfotainment/1.0',
      },
    ).timeout(const Duration(seconds: 12));

    if (resp.statusCode != 200) {
      throw RoutingException('Routing server returned HTTP ${resp.statusCode}');
    }

    final route = parseOsrmResponse(
      resp.body,
      destinationName: destinationName,
    );
    await _destinationDao.cacheRouteJson(
      sessionId: sessionId,
      routeJson: resp.body,
    );
    return route;
  }

  Future<NavigationRoute?> loadCachedRoute(
    String sessionId, {
    required String destinationName,
  }) async {
    final raw = await _destinationDao.getCachedRouteJson(sessionId);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (decoded['provider'] == 'mappls' && decoded['data'] is Map) {
      return parseMapplsDirectionsMap(
        Map<String, dynamic>.from(decoded['data'] as Map),
        destinationName: destinationName,
      );
    }
    return parseOsrmResponse(raw, destinationName: destinationName);
  }

  static NavigationRoute parseMapplsDirectionsMap(
    Map<String, dynamic> map, {
    required String destinationName,
  }) {
    final totalDistance = (map['totalDistanceMeters'] as num?)?.toDouble() ?? 0.0;
    final totalDuration = (map['totalDurationSeconds'] as num?)?.toDouble() ?? 0.0;

    final rawPoly = map['polyline'] as List<dynamic>? ?? const [];
    final polyline = rawPoly.map((item) {
      final pair = item as List<dynamic>;
      return LatLng((pair[0] as num).toDouble(), (pair[1] as num).toDouble());
    }).toList(growable: false);

    final rawSteps = map['steps'] as List<dynamic>? ?? const [];
    final steps = rawSteps.map((item) {
      final s = Map<String, dynamic>.from(item as Map);
      final type = (s['maneuverType'] as String?) ?? 'continue';
      final modifier = (s['maneuverModifier'] as String?) ?? '';
      final street = (s['streetName'] as String?)?.trim() ?? '';
      final rawInstr = (s['instruction'] as String?)?.trim() ?? '';
      final instruction = rawInstr.isNotEmpty
          ? rawInstr
          : formatInstruction(
              type: type,
              modifier: modifier,
              streetName: street,
              destinationName: destinationName,
            );

      return NavigationStep(
        instruction: instruction,
        streetName: street.isEmpty ? 'Unnamed road' : street,
        maneuverType: type,
        maneuverModifier: modifier,
        distanceMeters: (s['distanceMeters'] as num?)?.toDouble() ?? 0.0,
        durationSeconds: (s['durationSeconds'] as num?)?.toDouble() ?? 0.0,
        location: LatLng(
          (s['latitude'] as num).toDouble(),
          (s['longitude'] as num).toDouble(),
        ),
      );
    }).toList(growable: false);

    return NavigationRoute(
      polyline: polyline,
      steps: steps,
      totalDistanceMeters: totalDistance,
      totalDurationSeconds: totalDuration,
      cachedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static NavigationRoute parseOsrmResponse(
    String rawJson, {
    required String destinationName,
  }) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final code = decoded['code'] as String?;
    final routes = decoded['routes'] as List<dynamic>?;
    if (code != 'Ok' || routes == null || routes.isEmpty) {
      throw RoutingException('No route found ($code)');
    }

    final routeMap = routes.first as Map<String, dynamic>;
    final totalDistance = (routeMap['distance'] as num).toDouble();
    final totalDuration = (routeMap['duration'] as num).toDouble();
    final geometry = routeMap['geometry'] as Map<String, dynamic>;
    final rawCoords = geometry['coordinates'] as List<dynamic>;

    final polyline = rawCoords
        .map((c) {
          final pair = c as List<dynamic>;
          return LatLng(
            (pair[1] as num).toDouble(),
            (pair[0] as num).toDouble(),
          );
        })
        .toList(growable: false);

    final steps = <NavigationStep>[];
    final legs = routeMap['legs'] as List<dynamic>? ?? const [];
    for (final legRaw in legs) {
      final leg = legRaw as Map<String, dynamic>;
      final rawSteps = leg['steps'] as List<dynamic>? ?? const [];
      for (final stepRaw in rawSteps) {
        final step = stepRaw as Map<String, dynamic>;
        final maneuver = step['maneuver'] as Map<String, dynamic>? ?? const {};
        final locPair = maneuver['location'] as List<dynamic>?;
        if (locPair == null || locPair.length < 2) continue;

        final type = (maneuver['type'] as String?) ?? 'continue';
        final modifier = (maneuver['modifier'] as String?) ?? '';
        final street = (step['name'] as String?)?.trim() ?? '';
        final instruction = formatInstruction(
          type: type,
          modifier: modifier,
          streetName: street,
          destinationName: destinationName,
        );

        steps.add(
          NavigationStep(
            instruction: instruction,
            streetName: street.isEmpty ? 'Unnamed road' : street,
            maneuverType: type,
            maneuverModifier: modifier,
            distanceMeters: (step['distance'] as num?)?.toDouble() ?? 0.0,
            durationSeconds: (step['duration'] as num?)?.toDouble() ?? 0.0,
            location: LatLng(
              (locPair[1] as num).toDouble(),
              (locPair[0] as num).toDouble(),
            ),
          ),
        );
      }
    }

    return NavigationRoute(
      polyline: polyline,
      steps: steps,
      totalDistanceMeters: totalDistance,
      totalDurationSeconds: totalDuration,
      cachedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static String formatInstruction({
    required String type,
    required String modifier,
    required String streetName,
    required String destinationName,
  }) {
    final onto = streetName.isNotEmpty ? ' onto $streetName' : '';
    switch (type) {
      case 'depart':
        return streetName.isNotEmpty
            ? 'Head out on $streetName'
            : 'Start route toward $destinationName';
      case 'arrive':
        return 'Arrive at $destinationName';
      case 'roundabout':
      case 'rotary':
        return 'Enter roundabout$onto';
      case 'merge':
        return 'Merge $modifier$onto'.trim();
      case 'fork':
        return 'Keep $modifier$onto'.trim();
      case 'turn':
      case 'end of road':
      case 'new name':
        if (modifier.isEmpty || modifier == 'straight') {
          return 'Continue straight$onto';
        }
        return 'Turn ${modifier.replaceAll('_', ' ')}$onto';
      default:
        return modifier.isEmpty
            ? 'Continue$onto'
            : 'Continue ${modifier.replaceAll('_', ' ')}$onto';
    }
  }

  static double distanceMeters(LatLng a, LatLng b) {
    return _geoDistance.as(LengthUnit.Meter, a, b);
  }

  static double distanceToPolylineMeters(LatLng point, List<LatLng> polyline) {
    if (polyline.isEmpty) return double.infinity;
    var best = double.infinity;
    for (final vertex in polyline) {
      final d = distanceMeters(point, vertex);
      if (d < best) best = d;
    }
    return best;
  }

  static double computeBearingDegrees(LatLng from, LatLng to) {
    final lat1 = from.latitudeInRad;
    final lon1 = from.longitudeInRad;
    final lat2 = to.latitudeInRad;
    final lon2 = to.longitudeInRad;
    final dLon = lon2 - lon1;
    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final brng = math.atan2(y, x) * 180.0 / math.pi;
    return (brng + 360.0) % 360.0;
  }
}
