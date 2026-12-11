class DiscoveredDevice {
  const DiscoveredDevice({
    required this.address,
    required this.name,
    required this.rssi,
    required this.seenAtMs,
    this.deviceIdHash,
  });

  final String address;
  final String name;
  final int rssi;
  final int seenAtMs;
  final String? deviceIdHash;
}
