class ProtocolConstants {
  ProtocolConstants._();

  static const int protocolVersion = 1;
  static const int dedupCacheSize = 128;
}

enum MessageType {
  deviceConnected('DEVICE_CONNECTED'),
  deviceDisconnected('DEVICE_DISCONNECTED'),
  deviceStatus('DEVICE_STATUS'),
  heartbeat('HEARTBEAT'),
  ack('ACK'),
  syncRequest('SYNC_REQUEST'),
  syncResponse('SYNC_RESPONSE'),
  echoTest('ECHO_TEST'),
  navigationStart('NAVIGATION_START'),
  navigationStop('NAVIGATION_STOP'),
  navigationUpdate('NAVIGATION_UPDATE'),
  navigationPause('NAVIGATION_PAUSE'),
  callIncoming('CALL_INCOMING'),
  callAccept('CALL_ACCEPT'),
  callDecline('CALL_DECLINE'),
  callStatus('CALL_STATUS'),
  callEnded('CALL_ENDED'),
  notificationReceived('NOTIFICATION_RECEIVED'),
  notificationUpdated('NOTIFICATION_UPDATED'),
  notificationDismissed('NOTIFICATION_DISMISSED'),
  error('ERROR');

  const MessageType(this.wireValue);
  final String wireValue;

  static MessageType? fromWire(String? value) {
    if (value == null) return null;
    for (final type in MessageType.values) {
      if (type.wireValue == value) return type;
    }
    return null;
  }
}
