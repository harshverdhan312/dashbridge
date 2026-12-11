import 'package:flutter/services.dart';

class CallPermissionsStatus {
  const CallPermissionsStatus({
    this.readPhoneState = false,
    this.readCallLog = false,
    this.answerPhoneCalls = false,
    this.readContacts = false,
    this.isDefaultDialer = false,
    this.allRequiredGranted = false,
  });

  final bool readPhoneState;
  final bool readCallLog;
  final bool answerPhoneCalls;
  final bool readContacts;
  final bool isDefaultDialer;
  final bool allRequiredGranted;

  static CallPermissionsStatus fromMap(Map<String, dynamic>? map) {
    if (map == null) return const CallPermissionsStatus();
    return CallPermissionsStatus(
      readPhoneState: map['readPhoneState'] == true,
      readCallLog: map['readCallLog'] == true,
      answerPhoneCalls: map['answerPhoneCalls'] == true,
      readContacts: map['readContacts'] == true,
      isDefaultDialer: map['isDefaultDialer'] == true,
      allRequiredGranted: map['allRequiredGranted'] == true,
    );
  }
}

class CallActionResult {
  const CallActionResult({
    required this.success,
    required this.tier,
    this.errorCode,
    required this.message,
  });

  final bool success;
  final String tier;
  final String? errorCode;
  final String message;

  static CallActionResult fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return const CallActionResult(
        success: false,
        tier: 'unknown',
        errorCode: 'NO_RESPONSE',
        message: 'No response from Telecom bridge.',
      );
    }
    return CallActionResult(
      success: map['success'] == true,
      tier: map['tier'] as String? ?? 'unknown',
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String? ?? '',
    );
  }
}

class CallBridge {
  CallBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel = methodChannel ??
            const MethodChannel('com.smartconnect.smart_connect/call_methods'),
        _eventChannel = eventChannel ??
            const EventChannel('com.smartconnect.smart_connect/call_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<Map<String, dynamic>>? _broadcastEvents;

  Stream<Map<String, dynamic>> get events {
    _broadcastEvents ??= _eventChannel
        .receiveBroadcastStream()
        .map((dynamic item) => Map<String, dynamic>.from(item as Map));
    return _broadcastEvents!;
  }

  Future<CallPermissionsStatus> checkCallPermissions() async {
    final map =
        await _methodChannel.invokeMapMethod<String, dynamic>('checkCallPermissions');
    return CallPermissionsStatus.fromMap(map);
  }

  Future<CallPermissionsStatus> requestCallPermissions() async {
    final map =
        await _methodChannel.invokeMapMethod<String, dynamic>('requestCallPermissions');
    return CallPermissionsStatus.fromMap(map);
  }

  Future<void> startCallMonitoring() async {
    await _methodChannel.invokeMethod<void>('startCallMonitoring');
  }

  Future<void> stopCallMonitoring() async {
    await _methodChannel.invokeMethod<void>('stopCallMonitoring');
  }

  Future<CallActionResult> acceptCall() async {
    final map = await _methodChannel.invokeMapMethod<String, dynamic>('acceptCall');
    return CallActionResult.fromMap(map);
  }

  Future<CallActionResult> declineCall() async {
    final map = await _methodChannel.invokeMapMethod<String, dynamic>('declineCall');
    return CallActionResult.fromMap(map);
  }

  Future<bool> isDefaultDialer() async {
    return await _methodChannel.invokeMethod<bool>('isDefaultDialer') == true;
  }

  Future<bool> requestDefaultDialer() async {
    return await _methodChannel.invokeMethod<bool>('requestDefaultDialer') == true;
  }

  Future<void> emitSimulatedIncomingCall({
    String callerName = 'Aarav Sharma',
    String phoneNumber = '+91 98765 43210',
  }) async {
    await _methodChannel.invokeMethod<void>(
      'emitSimulatedIncomingCall',
      <String, dynamic>{
        'callerName': callerName,
        'phoneNumber': phoneNumber,
      },
    );
  }
}
