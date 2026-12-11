class NavigationDestination {
  const NavigationDestination({
    required this.destinationId,
    required this.name,
    required this.formattedAddress,
    required this.latitude,
    required this.longitude,
    this.placeId,
    this.lastUsedAtMs,
  });

  final String destinationId;
  final String name;
  final String formattedAddress;
  final double latitude;
  final double longitude;
  final String? placeId;
  final int? lastUsedAtMs;

  bool get hasValidCoordinates =>
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;

  Map<String, dynamic> toDbMap() {
    return <String, dynamic>{
      'destination_id': destinationId,
      'name': name,
      'formatted_address': formattedAddress,
      'latitude': latitude,
      'longitude': longitude,
      'place_id': placeId,
      'last_used_at_ms': lastUsedAtMs ?? DateTime.now().millisecondsSinceEpoch,
    };
  }

  static NavigationDestination fromDbMap(Map<String, dynamic> map) {
    return NavigationDestination(
      destinationId: map['destination_id'] as String,
      name: map['name'] as String,
      formattedAddress: map['formatted_address'] as String,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      placeId: map['place_id'] as String?,
      lastUsedAtMs: (map['last_used_at_ms'] as num?)?.toInt(),
    );
  }
}
