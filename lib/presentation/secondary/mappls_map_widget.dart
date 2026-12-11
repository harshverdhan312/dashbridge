import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

class MapplsNativeMapView extends StatefulWidget {
  const MapplsNativeMapView({
    super.key,
    required this.initialCenter,
    this.initialZoom = 15.0,
    this.polyline = const <LatLng>[],
    this.destination,
    this.destinationName,
    this.userLocation,
    this.bearing = 0.0,
    this.followUser = true,
    this.onUserPan,
  });

  final LatLng initialCenter;
  final double initialZoom;
  final List<LatLng> polyline;
  final LatLng? destination;
  final String? destinationName;
  final LatLng? userLocation;
  final double bearing;
  final bool followUser;
  final VoidCallback? onUserPan;

  @override
  State<MapplsNativeMapView> createState() => _MapplsNativeMapViewState();
}

class _MapplsNativeMapViewState extends State<MapplsNativeMapView> {
  MethodChannel? _channel;
  int _lastRouteHash = 0;
  LatLng? _lastUserLoc;

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('com.smartconnect.smart_connect/mappls_map_view_$viewId');
    ch.setMethodCallHandler((call) async {
      if (call.method == 'onUserPan') {
        widget.onUserPan?.call();
      }
      return null;
    });
    _channel = ch;
    _pushRoute();
    _pushUserLocation(forceCamera: true);
  }

  @override
  void didUpdateWidget(covariant MapplsNativeMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_channel == null) return;

    final routeHash = Object.hash(
      widget.polyline.length,
      widget.destination?.latitude,
      widget.destination?.longitude,
    );
    if (routeHash != _lastRouteHash) {
      _pushRoute();
    }

    if (widget.userLocation != _lastUserLoc ||
        (widget.followUser && !oldWidget.followUser)) {
      _pushUserLocation(forceCamera: widget.followUser);
    }
  }

  Future<void> _pushRoute() async {
    final ch = _channel;
    if (ch == null) return;
    _lastRouteHash = Object.hash(
      widget.polyline.length,
      widget.destination?.latitude,
      widget.destination?.longitude,
    );
    await ch.invokeMethod<void>('setRoute', <String, dynamic>{
      'points': widget.polyline
          .map((p) => <double>[p.latitude, p.longitude])
          .toList(growable: false),
      if (widget.destination != null) 'destLat': widget.destination!.latitude,
      if (widget.destination != null) 'destLng': widget.destination!.longitude,
      if (widget.destinationName != null) 'destName': widget.destinationName,
    });
  }

  Future<void> _pushUserLocation({required bool forceCamera}) async {
    final ch = _channel;
    final user = widget.userLocation;
    if (ch == null || user == null) return;
    _lastUserLoc = user;

    await ch.invokeMethod<void>('updateUserLocation', <String, dynamic>{
      'lat': user.latitude,
      'lng': user.longitude,
    });

    if (forceCamera) {
      await ch.invokeMethod<void>('updateCamera', <String, dynamic>{
        'lat': user.latitude,
        'lng': user.longitude,
        'zoom': widget.initialZoom,
        'bearing': widget.bearing,
        'tilt': 35.0,
      });
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const viewType = 'com.smartconnect.smart_connect/mappls_map_view';
    final creationParams = <String, dynamic>{
      'initialLat': widget.initialCenter.latitude,
      'initialLng': widget.initialCenter.longitude,
      'initialZoom': widget.initialZoom,
    };

    return PlatformViewLink(
      viewType: viewType,
      surfaceFactory: (context, controller) {
        return AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        );
      },
      onCreatePlatformView: (params) {
        return PlatformViewsService.initSurfaceAndroidView(
          id: params.id,
          viewType: viewType,
          layoutDirection: TextDirection.ltr,
          creationParams: creationParams,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener((id) {
            params.onPlatformViewCreated(id);
            _onPlatformViewCreated(id);
          })
          ..create();
      },
    );
  }
}
