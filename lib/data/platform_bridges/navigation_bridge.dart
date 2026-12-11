import 'dart:async';

import 'package:flutter/services.dart';

class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.speedMps,
    required this.bearing,
    required this.accuracyMeters,
  });

  final double latitude;
  final double longitude;
  final double speedMps;
  final double bearing;
  final double accuracyMeters;

  double get speedKmh => speedMps * 3.6;

  static LocationFix fromMap(Map<String, dynamic> map) {
    return LocationFix(
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      speedMps: (map['speedMps'] as num?)?.toDouble() ?? 0.0,
      bearing: (map['bearing'] as num?)?.toDouble() ?? 0.0,
      accuracyMeters: (map['accuracyMeters'] as num?)?.toDouble() ?? 50.0,
    );
  }
}

class ConnectivityStatus {
  const ConnectivityStatus({
    this.isWifiConnected = false,
    this.hasValidatedInternet = false,
    this.isGpsEnabled = false,
  });

  final bool isWifiConnected;
  final bool hasValidatedInternet;
  final bool isGpsEnabled;

  static ConnectivityStatus fromMap(Map<String, dynamic> map) {
    return ConnectivityStatus(
      isWifiConnected: map['isWifiConnected'] == true,
      hasValidatedInternet: map['hasValidatedInternet'] == true,
      isGpsEnabled: map['isGpsEnabled'] == true,
    );
  }
}

class NavigationBridge {
  NavigationBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel('com.smartconnect.smart_connect/nav_methods'),
        _eventChannel =
            eventChannel ?? const EventChannel('com.smartconnect.smart_connect/nav_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<Map<String, dynamic>>? _broadcastEvents;

  Stream<Map<String, dynamic>> get events {
    _broadcastEvents ??= _eventChannel
        .receiveBroadcastStream()
        .map((dynamic item) => Map<String, dynamic>.from(item as Map));
    return _broadcastEvents!;
  }

  Future<bool> checkLocationPermission() async {
    return await _methodChannel.invokeMethod<bool>('checkLocationPermission') == true;
  }

  Future<bool> requestLocationPermission() async {
    return await _methodChannel.invokeMethod<bool>('requestLocationPermission') == true;
  }

  Future<bool> startLocationTracking(String destinationName) async {
    return await _methodChannel.invokeMethod<bool>(
          'startLocationTracking',
          <String, dynamic>{'destinationName': destinationName},
        ) ==
        true;
  }

  Future<void> stopLocationTracking() async {
    await _methodChannel.invokeMethod<void>('stopLocationTracking');
  }

  Future<LocationFix?> getLastKnownLocation() async {
    final map = await _methodChannel.invokeMapMethod<String, dynamic>('getLastKnownLocation');
    if (map == null) return null;
    return LocationFix.fromMap(map);
  }

  Future<LocationFix?> getCurrentLocation() async {
    final map = await _methodChannel.invokeMapMethod<String, dynamic>('getCurrentLocation');
    if (map == null) return null;
    return LocationFix.fromMap(map);
  }

  Future<ConnectivityStatus> getConnectivityStatus() async {
    final map = await _methodChannel.invokeMapMethod<String, dynamic>('getConnectivityStatus');
    if (map == null) return const ConnectivityStatus();
    return ConnectivityStatus.fromMap(map);
  }

  Future<Map<String, dynamic>> getDeviceTelemetry() async {
    final map = await _methodChannel.invokeMapMethod<String, dynamic>('getDeviceTelemetry');
    return map ?? <String, dynamic>{};
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    await _methodChannel.invokeMethod<void>('requestIgnoreBatteryOptimizations');
  }

  Future<List<Map<String, dynamic>>> mapplsAutoSuggest(
    String query, {
    double? proximityLat,
    double? proximityLng,
  }) async {
    final list = await _methodChannel.invokeListMethod<dynamic>(
      'mapplsAutoSuggest',
      <String, dynamic>{
        'query': query,
        'proximityLat': ?proximityLat,
        'proximityLng': ?proximityLng,
      },
    );
    if (list == null) return const <Map<String, dynamic>>[];
    return list
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> resolveMapplsPin(String mapplsPin) async {
    return _methodChannel.invokeMapMethod<String, dynamic>(
      'resolveMapplsPin',
      <String, dynamic>{'mapplsPin': mapplsPin},
    );
  }

  Future<Map<String, dynamic>?> mapplsDirections({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    return _methodChannel.invokeMapMethod<String, dynamic>(
      'mapplsDirections',
      <String, dynamic>{
        'originLat': originLat,
        'originLng': originLng,
        'destLat': destLat,
        'destLng': destLng,
      },
    );
  }

  Future<void> openHotspotSettings() async {
    await _methodChannel.invokeMethod<void>('openHotspotSettings');
  }

  Future<void> openWifiSettings() async {
    await _methodChannel.invokeMethod<void>('openWifiSettings');
  }

  Future<void> openLocationSettings() async {
    await _methodChannel.invokeMethod<void>('openLocationSettings');
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    await _methodChannel.invokeMethod<void>(
      'setKeepScreenOn',
      <String, dynamic>{'enabled': enabled},
    );
  }
}
