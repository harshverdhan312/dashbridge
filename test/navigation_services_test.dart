import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:smart_connect/data/models/navigation_destination.dart';
import 'package:smart_connect/domain/navigation/destination_search_service.dart';
import 'package:smart_connect/domain/navigation/routing_service.dart';

void main() {
  group('OsmDestinationSearchService', () {
    test('parses Photon results for PSIT Kanpur', () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'photon.komoot.io');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'features': [
              <String, dynamic>{
                'geometry': <String, dynamic>{
                  'coordinates': [80.192481, 26.449923],
                },
                'properties': <String, dynamic>{
                  'osm_id': 8839201,
                  'name': 'PSIT Kanpur',
                  'district': 'Bhauti',
                  'city': 'Kanpur',
                  'state': 'Uttar Pradesh',
                  'country': 'India',
                },
              },
            ],
          }),
          200,
        );
      });

      final service = OsmDestinationSearchService(client: client);
      final results = await service.search('PSIT Kanpur');

      expect(results, hasLength(1));
      expect(results.first.name, 'PSIT Kanpur');
      expect(results.first.latitude, closeTo(26.449923, 0.0001));
      expect(results.first.longitude, closeTo(80.192481, 0.0001));
      expect(results.first.formattedAddress, contains('Kanpur'));
    });

    test('falls back to Nominatim when Photon returns error', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'photon.komoot.io') {
          return http.Response('Upstream error', 503);
        }
        return http.Response(
          jsonEncode([
            <String, dynamic>{
              'place_id': 12345,
              'name': 'PSIT Kanpur',
              'display_name': 'PSIT Kanpur, Bhauti, Kanpur, UP, India',
              'lat': '26.449923',
              'lon': '80.192481',
            },
          ]),
          200,
        );
      });

      final service = OsmDestinationSearchService(client: client);
      final results = await service.search('PSIT Kanpur');

      expect(results, hasLength(1));
      expect(results.first.destinationId, 'nom-12345');
      expect(results.first.hasValidCoordinates, isTrue);
    });

    test('passes proximity bias and sorts nearby results first', () async {
      final client = MockClient((request) async {
        expect(request.url.queryParameters['lat'], '26.45000');
        expect(request.url.queryParameters['lon'], '80.19000');
        expect(request.url.queryParameters['location_bias_scale'], '0.5');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'features': [
              <String, dynamic>{
                'geometry': <String, dynamic>{
                  'coordinates': [77.2090, 28.6139], // Delhi (far)
                },
                'properties': <String, dynamic>{
                  'osm_id': 1,
                  'name': 'Mall Far',
                },
              },
              <String, dynamic>{
                'geometry': <String, dynamic>{
                  'coordinates': [80.1925, 26.4499], // Kanpur (near)
                },
                'properties': <String, dynamic>{
                  'osm_id': 2,
                  'name': 'Mall Near',
                },
              },
            ],
          }),
          200,
        );
      });

      final service = OsmDestinationSearchService(client: client);
      final results = await service.search(
        'Mall',
        proximityLat: 26.45,
        proximityLng: 80.19,
      );

      expect(results, hasLength(2));
      expect(results.first.name, 'Mall Near');
      expect(results.last.name, 'Mall Far');
    });
  });

  group('RoutingService', () {
    test('parses OSRM GeoJSON polyline and step maneuvers', () {
      final rawOsrm = jsonEncode(<String, dynamic>{
        'code': 'Ok',
        'routes': [
          <String, dynamic>{
            'distance': 4250.5,
            'duration': 540.0,
            'geometry': <String, dynamic>{
              'type': 'LineString',
              'coordinates': [
                [80.3319, 26.4499],
                [80.2500, 26.4500],
                [80.1925, 26.4499],
              ],
            },
            'legs': [
              <String, dynamic>{
                'steps': [
                  <String, dynamic>{
                    'name': 'GT Road',
                    'distance': 2100.0,
                    'duration': 240.0,
                    'maneuver': <String, dynamic>{
                      'type': 'depart',
                      'modifier': 'straight',
                      'location': [80.3319, 26.4499],
                    },
                  },
                  <String, dynamic>{
                    'name': 'NH 19',
                    'distance': 2150.5,
                    'duration': 300.0,
                    'maneuver': <String, dynamic>{
                      'type': 'turn',
                      'modifier': 'left',
                      'location': [80.2500, 26.4500],
                    },
                  },
                  <String, dynamic>{
                    'name': '',
                    'distance': 0.0,
                    'duration': 0.0,
                    'maneuver': <String, dynamic>{
                      'type': 'arrive',
                      'location': [80.1925, 26.4499],
                    },
                  },
                ],
              },
            ],
          },
        ],
      });

      final route = RoutingService.parseOsrmResponse(
        rawOsrm,
        destinationName: 'PSIT Kanpur',
      );

      expect(route.polyline, hasLength(3));
      expect(route.steps, hasLength(3));
      expect(route.steps[0].instruction, 'Head out on GT Road');
      expect(route.steps[1].instruction, 'Turn left onto NH 19');
      expect(route.steps[2].instruction, 'Arrive at PSIT Kanpur');
      expect(route.totalDistanceMeters, closeTo(4250.5, 0.1));
    });

    test('validates destination coordinate bounds', () {
      const valid = NavigationDestination(
        destinationId: '1',
        name: 'PSIT Kanpur',
        formattedAddress: 'Kanpur',
        latitude: 26.4499,
        longitude: 80.1925,
      );
      const invalid = NavigationDestination(
        destinationId: '2',
        name: 'Invalid',
        formattedAddress: 'Nowhere',
        latitude: 120.0,
        longitude: 80.0,
      );

      expect(valid.hasValidCoordinates, isTrue);
      expect(invalid.hasValidCoordinates, isFalse);
    });

    test('computes polyline distance and bearing accurately', () {
      final line = <LatLng>[
        const LatLng(26.4499, 80.3319),
        const LatLng(26.4499, 80.1925),
      ];
      final onLine = RoutingService.distanceToPolylineMeters(
        const LatLng(26.4499, 80.3319),
        line,
      );
      expect(onLine, lessThan(1.0));

      final bearingWest = RoutingService.computeBearingDegrees(
        const LatLng(26.4499, 80.3319),
        const LatLng(26.4499, 80.1925),
      );
      expect(bearingWest, closeTo(270.0, 1.0));
    });

    test('parses Mappls directions response map with traffic ETA steps', () {
      final route = RoutingService.parseMapplsDirectionsMap(
        <String, dynamic>{
          'totalDistanceMeters': 12450.0,
          'totalDurationSeconds': 1020.0,
          'polyline': [
            [26.4499, 80.3319],
            [26.4499, 80.1925],
          ],
          'steps': [
            <String, dynamic>{
              'instruction': 'Turn left onto NH 19',
              'streetName': 'NH 19',
              'maneuverType': 'turn',
              'maneuverModifier': 'left',
              'distanceMeters': 4500.0,
              'durationSeconds': 420.0,
              'latitude': 26.4499,
              'longitude': 80.2500,
            },
          ],
        },
        destinationName: 'PSIT Kanpur',
      );

      expect(route.totalDistanceMeters, closeTo(12450.0, 0.1));
      expect(route.totalDurationSeconds, closeTo(1020.0, 0.1));
      expect(route.polyline, hasLength(2));
      expect(route.steps.single.instruction, 'Turn left onto NH 19');
    });
  });
}
