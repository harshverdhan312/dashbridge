class BleConstants {
  BleConstants._();

  static const String serviceUuid = '7A4E0001-6B2C-4F19-9D8A-3C5E10B4A900';
  static const String txEventCharUuid = '7A4E0002-6B2C-4F19-9D8A-3C5E10B4A900';
  static const String rxCommandCharUuid = '7A4E0003-6B2C-4F19-9D8A-3C5E10B4A900';
  static const String deviceInfoCharUuid = '7A4E0004-6B2C-4F19-9D8A-3C5E10B4A900';

  static const String methodChannelName = 'com.smartconnect.smart_connect/ble_methods';
  static const String eventChannelName = 'com.smartconnect.smart_connect/ble_events';

  static const int defaultMtu = 23;
  static const int requestedMtu = 517;
  static const int maxAttributeBytes = 512;
  static const Duration heartbeatInterval = Duration(seconds: 10);
  static const Duration ackTimeout = Duration(milliseconds: 2500);
  static const int maxAckRetries = 2;
}
