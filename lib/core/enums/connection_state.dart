enum BleConnectionState {
  disconnected('disconnected'),
  advertising('advertising'),
  scanning('scanning'),
  connecting('connecting'),
  discovering('discovering'),
  authenticating('authenticating'),
  connected('connected'),
  reconnecting('reconnecting'),
  error('error');

  const BleConnectionState(this.wireValue);
  final String wireValue;

  static BleConnectionState fromWire(String? value) {
    return BleConnectionState.values.firstWhere(
      (s) => s.wireValue == value,
      orElse: () => BleConnectionState.disconnected,
    );
  }

  bool get isLinkActive =>
      this == BleConnectionState.authenticating ||
      this == BleConnectionState.connected;
}
