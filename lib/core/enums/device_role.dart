enum DeviceRole {
  unassigned('unassigned'),
  primary('primary'),
  secondary('secondary');

  const DeviceRole(this.wireValue);
  final String wireValue;

  static DeviceRole fromWire(String? value) {
    return DeviceRole.values.firstWhere(
      (role) => role.wireValue == value,
      orElse: () => DeviceRole.unassigned,
    );
  }
}
