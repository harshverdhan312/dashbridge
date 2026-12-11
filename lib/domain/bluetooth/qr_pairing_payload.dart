class QrPairingPayload {
  const QrPairingPayload({
    required this.secondaryDeviceId,
    required this.secondaryName,
    required this.pairingSecret,
  });

  final String secondaryDeviceId;
  final String secondaryName;
  final String pairingSecret;

  String toUriString() {
    return Uri(
      scheme: 'smartconnect',
      host: 'pair',
      queryParameters: <String, String>{
        'v': '1',
        'sid': secondaryDeviceId,
        'sname': secondaryName,
        'sec': pairingSecret,
      },
    ).toString();
  }

  static QrPairingPayload? tryParse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'smartconnect' || uri.host != 'pair') {
      return null;
    }
    final sid = uri.queryParameters['sid']?.trim() ?? '';
    final sname = uri.queryParameters['sname']?.trim() ?? 'Secondary Display';
    final sec = uri.queryParameters['sec']?.trim() ?? '';
    if (sid.isEmpty || sec.length < 6) {
      return null;
    }
    return QrPairingPayload(
      secondaryDeviceId: sid,
      secondaryName: sname,
      pairingSecret: sec,
    );
  }
}
