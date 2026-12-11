import 'package:flutter/services.dart';

class InstalledAppInfo {
  const InstalledAppInfo({
    required this.packageName,
    required this.appName,
  });

  final String packageName;
  final String appName;
}

class NotificationBridge {
  NotificationBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel = methodChannel ??
            const MethodChannel('com.smartconnect.smart_connect/notification_methods'),
        _eventChannel = eventChannel ??
            const EventChannel('com.smartconnect.smart_connect/notification_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<Map<String, dynamic>>? _broadcastEvents;

  Stream<Map<String, dynamic>> get events {
    _broadcastEvents ??= _eventChannel
        .receiveBroadcastStream()
        .map((dynamic item) => Map<String, dynamic>.from(item as Map));
    return _broadcastEvents!;
  }

  Future<bool> isNotificationAccessEnabled() async {
    return await _methodChannel.invokeMethod<bool>('isNotificationAccessEnabled') ==
        true;
  }

  Future<void> openNotificationAccessSettings() async {
    await _methodChannel.invokeMethod<void>('openNotificationAccessSettings');
  }

  Future<List<String>> getAllowedPackages() async {
    final result =
        await _methodChannel.invokeListMethod<String>('getAllowedPackages');
    return result ?? const <String>[];
  }

  Future<void> setAllowedPackages(List<String> packages) async {
    await _methodChannel.invokeMethod<void>(
      'setAllowedPackages',
      <String, dynamic>{'packages': packages},
    );
  }

  Future<void> setMirroringEnabled(bool enabled) async {
    await _methodChannel.invokeMethod<void>(
      'setMirroringEnabled',
      <String, dynamic>{'enabled': enabled},
    );
  }

  Future<List<InstalledAppInfo>> getInstalledApps() async {
    final list = await _methodChannel.invokeListMethod<dynamic>('getInstalledApps');
    if (list == null) return const <InstalledAppInfo>[];
    return list.map((dynamic item) {
      final map = Map<String, dynamic>.from(item as Map);
      return InstalledAppInfo(
        packageName: map['packageName'] as String? ?? '',
        appName: map['appName'] as String? ?? '',
      );
    }).toList();
  }

  Future<void> emitSimulatedNotification({
    String title = 'Rohan Verma',
    String body = 'Reached PSIT junction, waiting near the gate.',
    String appName = 'WhatsApp',
    String packageName = 'com.whatsapp',
  }) async {
    await _methodChannel.invokeMethod<void>(
      'emitSimulatedNotification',
      <String, dynamic>{
        'title': title,
        'body': body,
        'appName': appName,
        'packageName': packageName,
      },
    );
  }
}
