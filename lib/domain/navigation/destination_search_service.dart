import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:smart_connect/data/models/navigation_destination.dart';
import 'package:smart_connect/data/platform_bridges/navigation_bridge.dart';
import 'package:smart_connect/domain/navigation/routing_service.dart';

class SearchNetworkException implements Exception {
  SearchNetworkException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract class DestinationSearchProvider {
  Future<List<NavigationDestination>> search(
    String query, {
    double? proximityLat,
    double? proximityLng,
  });

  Future<NavigationDestination> resolveDestination(
    NavigationDestination destination,
  ) async =>
      destination;
}

/// Primary India-first search powered by Mappls AutoSuggest & PlaceDetail,
/// with automatic fallback to Photon / OpenStreetMap Nominatim.
class MapplsDestinationSearchService implements DestinationSearchProvider {
  MapplsDestinationSearchService({
    NavigationBridge? bridge,
    OsmDestinationSearchService? fallback,
  })  : _bridge = bridge ?? NavigationBridge(),
        _fallback = fallback ?? OsmDestinationSearchService();

  final NavigationBridge _bridge;
  final OsmDestinationSearchService _fallback;

  @override
  Future<List<NavigationDestination>> search(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const <NavigationDestination>[];

    try {
      final rawList = await _bridge.mapplsAutoSuggest(
        trimmed,
        proximityLat: proximityLat,
        proximityLng: proximityLng,
      );
      if (rawList.isNotEmpty) {
        return rawList.take(10).map((m) {
          final pin = m['mapplsPin'] as String?;
          final lat = (m['latitude'] as num?)?.toDouble();
          final lng = (m['longitude'] as num?)?.toDouble();
          final hasCoords = lat != null && lng != null;
          return NavigationDestination(
            destinationId: m['destinationId'] as String? ??
                pin ??
                '${m['name']}_${lat}_$lng',
            name: m['name'] as String? ?? trimmed,
            formattedAddress: m['formattedAddress'] as String? ?? '',
            latitude: hasCoords ? lat : 0.0,
            longitude: hasCoords ? lng : 0.0,
            placeId: pin != null ? 'mappls:$pin' : null,
          );
        }).toList(growable: false);
      }
    } catch (_) {
      // Fall back to OSM search if Mappls throws or is offline.
    }

    return _fallback.search(
      trimmed,
      proximityLat: proximityLat,
      proximityLng: proximityLng,
    );
  }

  @override
  Future<NavigationDestination> resolveDestination(
    NavigationDestination destination,
  ) async {
    final placeId = destination.placeId;
    if ((destination.latitude == 0.0 && destination.longitude == 0.0) &&
        placeId != null &&
        placeId.startsWith('mappls:')) {
      final pin = placeId.substring('mappls:'.length);
      final resolved = await _bridge.resolveMapplsPin(pin);
      if (resolved != null) {
        final lat = (resolved['latitude'] as num?)?.toDouble();
        final lng = (resolved['longitude'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          return NavigationDestination(
            destinationId: destination.destinationId,
            name: (resolved['name'] as String?) ?? destination.name,
            formattedAddress:
                (resolved['address'] as String?) ?? destination.formattedAddress,
            latitude: lat,
            longitude: lng,
            placeId: placeId,
            lastUsedAtMs: destination.lastUsedAtMs,
          );
        }
      }
    }
    return destination;
  }
}

/// Free geocoding/search implementation backed by Photon (Komoot/OSM) with
/// OpenStreetMap Nominatim fallback.
class OsmDestinationSearchService extends DestinationSearchProvider {
  OsmDestinationSearchService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'DashBridgeVehicleInfotainment/1.0',
    'Accept': 'application/json',
  };

  @override
  Future<List<NavigationDestination>> search(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const <NavigationDestination>[];

    List<NavigationDestination> results = const <NavigationDestination>[];
    try {
      results = await _searchPhoton(
        trimmed,
        proximityLat: proximityLat,
        proximityLng: proximityLng,
      );
    } catch (_) {
      // Fall through to Nominatim fallback.
    }

    if (results.isEmpty) {
      try {
        results = await _searchNominatim(
          trimmed,
          proximityLat: proximityLat,
          proximityLng: proximityLng,
        );
      } catch (e) {
        throw SearchNetworkException(
          'Destination search failed. Check internet connectivity ($e).',
        );
      }
    }

    if (proximityLat != null && proximityLng != null && results.length > 1) {
      results = _rankByProximity(
        results,
        userLat: proximityLat,
        userLng: proximityLng,
      );
    }

    return results.take(8).toList(growable: false);
  }

  List<NavigationDestination> _rankByProximity(
    List<NavigationDestination> items, {
    required double userLat,
    required double userLng,
  }) {
    final userPoint = LatLng(userLat, userLng);
    final sorted = List<NavigationDestination>.from(items);
    sorted.sort((a, b) {
      final distA = RoutingService.distanceMeters(
        userPoint,
        LatLng(a.latitude, a.longitude),
      );
      final distB = RoutingService.distanceMeters(
        userPoint,
        LatLng(b.latitude, b.longitude),
      );
      return distA.compareTo(distB);
    });
    return sorted;
  }

  Future<List<NavigationDestination>> _searchPhoton(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    final params = <String, String>{
      'q': query,
      'limit': '15',
    };
    if (proximityLat != null && proximityLng != null) {
      params['lat'] = proximityLat.toStringAsFixed(5);
      params['lon'] = proximityLng.toStringAsFixed(5);
      params['location_bias_scale'] = '0.5';
    }
    final uri = Uri.https('photon.komoot.io', '/api/', params);
    final resp = await _client.get(uri, headers: _headers).timeout(
          const Duration(seconds: 8),
        );
    if (resp.statusCode != 200) {
      throw SearchNetworkException('Photon returned HTTP ${resp.statusCode}');
    }

    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final features = json['features'] as List<dynamic>? ?? const [];
    final results = <NavigationDestination>[];

    for (final rawFeature in features) {
      final feature = rawFeature as Map<String, dynamic>;
      final geometry = feature['geometry'] as Map<String, dynamic>?;
      final coords = geometry?['coordinates'] as List<dynamic>?;
      final props = feature['properties'] as Map<String, dynamic>? ?? const {};
      if (coords == null || coords.length < 2) continue;

      final lng = (coords[0] as num).toDouble();
      final lat = (coords[1] as num).toDouble();
      final name = (props['name'] as String?)?.trim() ??
          (props['street'] as String?)?.trim() ??
          query;
      final addressParts = <String?>[
        props['street'] as String?,
        props['district'] as String?,
        props['city'] as String?,
        props['state'] as String?,
        props['country'] as String?,
      ].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

      final osmId = props['osm_id']?.toString() ?? '${lat}_$lng';
      results.add(
        NavigationDestination(
          destinationId: 'photon-$osmId',
          name: name,
          formattedAddress:
              addressParts.isEmpty ? '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}' : addressParts.join(', '),
          latitude: lat,
          longitude: lng,
          placeId: 'osm:$osmId',
        ),
      );
    }
    return results;
  }

  Future<List<NavigationDestination>> _searchNominatim(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    final params = <String, String>{
      'q': query,
      'format': 'jsonv2',
      'limit': '15',
    };
    if (proximityLat != null && proximityLng != null) {
      final minLon = (proximityLng - 1.5).clamp(-180.0, 180.0);
      final maxLon = (proximityLng + 1.5).clamp(-180.0, 180.0);
      final minLat = (proximityLat - 1.5).clamp(-90.0, 90.0);
      final maxLat = (proximityLat + 1.5).clamp(-90.0, 90.0);
      params['viewbox'] =
          '${minLon.toStringAsFixed(4)},${maxLat.toStringAsFixed(4)},${maxLon.toStringAsFixed(4)},${minLat.toStringAsFixed(4)}';
    }
    final uri = Uri.https(
      'nominatim.openstreetmap.org',
      '/search',
      params,
    );
    final resp = await _client.get(uri, headers: _headers).timeout(
          const Duration(seconds: 8),
        );
    if (resp.statusCode != 200) {
      throw SearchNetworkException('Nominatim returned HTTP ${resp.statusCode}');
    }

    final list = jsonDecode(resp.body) as List<dynamic>;
    final results = <NavigationDestination>[];
    for (final item in list) {
      final map = item as Map<String, dynamic>;
      final lat = double.tryParse(map['lat']?.toString() ?? '');
      final lng = double.tryParse(map['lon']?.toString() ?? '');
      if (lat == null || lng == null) continue;

      final displayName = (map['display_name'] as String?) ?? query;
      final shortName = (map['name'] as String?)?.trim();
      final placeId = map['place_id']?.toString() ?? '${lat}_$lng';

      results.add(
        NavigationDestination(
          destinationId: 'nom-$placeId',
          name: (shortName != null && shortName.isNotEmpty)
              ? shortName
              : displayName.split(',').first.trim(),
          formattedAddress: displayName,
          latitude: lat,
          longitude: lng,
          placeId: 'nom:$placeId',
        ),
      );
    }
    return results;
  }
}
