enum DashboardMode {
  motorcycle('motorcycle'),
  car('car');

  const DashboardMode(this.wireValue);
  final String wireValue;

  static DashboardMode fromWire(String? value) {
    return DashboardMode.values.firstWhere(
      (m) => m.wireValue == value,
      orElse: () => DashboardMode.motorcycle,
    );
  }
}
