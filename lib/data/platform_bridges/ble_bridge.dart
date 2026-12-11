import 'dart:async';

import 'package:flutter/services.dart';
import 'package:smart_connect/core/constants/ble_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';

class BluetoothInitResult {
  const BluetoothInitResult({
    required this.isSupported,
    required this.isEnabled,
    required this.canAdvertise,
  });

  final bool isSupported;
  final bool isEnabled;
  final bool canAdvertise;
}

class PermissionGrantResult {
  const PermissionGrantResult({
    required this.allGranted,
    required this.deniedPermissions,
    required this.permanentlyDenied,
  });

  final bool allGranted;
  final List<String> deniedPermissions;
  final List<String> permanentlyDenied;
}

class BleBridge {
  BleBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(BleConstants.methodChannelName),
        _eventChannel =
            eventChannel ?? const EventChannel(BleConstants.eventChannelName);

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Stream<Map<String, dynamic>>? _broadcastEvents;

  Stream<Map<String, dynamic>> get events {
    _broadcastEvents ??= _eventChannel
        .receiveBroadcastStream()
        .map((dynamic item) => Map<String, dynamic>.from(item as Map));
    return _broadcastEvents!;
  }

  Future<BluetoothInitResult> initializeBluetooth(DeviceRole role) async {
    final result = await _methodChannel.invokeMapMethod<String, dynamic>(
      'initializeBluetooth',
      <String, dynamic>{'role': role.wireValue},
    );
    return BluetoothInitResult(
      isSupported: result?['isSupported'] == true,
      isEnabled: result?['isEnabled'] == true,
      canAdvertise: result?['canAdvertise'] == true,
    );
  }

  Future<PermissionGrantResult> checkPermissions(DeviceRole role) async {
    final result = await _methodChannel.invokeMapMethod<String, dynamic>(
      'checkPermissions',
      <String, dynamic>{'role': role.wireValue},
    );
    return _parsePermissionResult(result);
  }

  Future<PermissionGrantResult> requestPermissions(DeviceRole role) async {
    final result = await _methodChannel.invokeMapMethod<String, dynamic>(
      'requestPermissions',
      <String, dynamic>{'role': role.wireValue},
    );
    return _parsePermissionResult(result);
  }

  Future<void> openAppSettings() async {
    await _methodChannel.invokeMethod<void>('openAppSettings');
  }

  Future<bool> startAdvertising({
    required String deviceName,
    required String deviceInfoJson,
    String? deviceIdHash,
  }) async {
    final started = await _methodChannel.invokeMethod<bool>(
      'startAdvertising',
      <String, dynamic>{
        'deviceName': deviceName,
        'deviceInfoJson': deviceInfoJson,
        'deviceIdHash': ?deviceIdHash,
      },
    );
    return started == true;
  }

  Future<void> stopAdvertising() async {
    await _methodChannel.invokeMethod<void>('stopAdvertising');
  }

  Future<bool> startScan() async {
    final started = await _methodChannel.invokeMethod<bool>('startScan');
    return started == true;
  }

  Future<void> stopScan() async {
    await _methodChannel.invokeMethod<void>('stopScan');
  }

  Future<bool> connectToDevice(String address) async {
    final started = await _methodChannel.invokeMethod<bool>(
      'connectToDevice',
      <String, dynamic>{'address': address},
    );
    return started == true;
  }

  Future<void> disconnect() async {
    await _methodChannel.invokeMethod<void>('disconnect');
  }

  Future<bool> sendPayload(String jsonPayload) async {
    final sent = await _methodChannel.invokeMethod<bool>(
      'sendPayload',
      <String, dynamic>{'payload': jsonPayload},
    );
    return sent == true;
  }

  PermissionGrantResult _parsePermissionResult(Map<String, dynamic>? map) {
    final denied = (map?['deniedPermissions'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    final permDenied = (map?['permanentlyDenied'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    return PermissionGrantResult(
      allGranted: map?['allGranted'] == true,
      deniedPermissions: denied,
      permanentlyDenied: permDenied,
    );
  }
}
