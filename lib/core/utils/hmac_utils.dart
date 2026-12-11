import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

class HmacUtils {
  HmacUtils._();

  static final Random _random = Random.secure();

  static String generateSixDigitPin() {
    final code = _random.nextInt(900000) + 100000;
    return code.toString();
  }

  static String generatePairingSecret({int length = 16}) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List<String>.generate(
      length,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
  }

  static String deviceIdHashHex(String deviceId) {
    final digest = sha256.convert(utf8.encode(deviceId)).toString();
    return digest.substring(0, 8);
  }

  static String deriveSessionToken({
    required String pin,
    required String salt,
  }) {
    final digest = sha256.convert(utf8.encode('smart-connect:$pin:$salt'));
    return digest.toString();
  }

  static String computeMessageHmac({
    required String secret,
    required int version,
    required String messageId,
    required int sequenceNumber,
    required String messageType,
    required int timestampMs,
    required Map<String, dynamic> payload,
  }) {
    final canonicalPayload = _canonicalJson(payload);
    final data =
        '$version|$messageId|$sequenceNumber|$messageType|$timestampMs|$canonicalPayload';
    final hmac = Hmac(sha256, utf8.encode(secret));
    return hmac.convert(utf8.encode(data)).toString();
  }

  static bool verifyMessageHmac({
    required String secret,
    required String? expectedHmac,
    required int version,
    required String messageId,
    required int sequenceNumber,
    required String messageType,
    required int timestampMs,
    required Map<String, dynamic> payload,
  }) {
    if (expectedHmac == null || expectedHmac.isEmpty) return false;
    final actual = computeMessageHmac(
      secret: secret,
      version: version,
      messageId: messageId,
      sequenceNumber: sequenceNumber,
      messageType: messageType,
      timestampMs: timestampMs,
      payload: payload,
    );
    return _constantTimeEquals(actual, expectedHmac);
  }

  static String _canonicalJson(dynamic value) {
    if (value is Map) {
      final sortedKeys = value.keys.map((k) => k.toString()).toList()..sort();
      final entries = sortedKeys
          .map((k) => '${jsonEncode(k)}:${_canonicalJson(value[k])}')
          .join(',');
      return '{$entries}';
    }
    if (value is List) {
      return '[${value.map(_canonicalJson).join(',')}]';
    }
    return jsonEncode(value);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
