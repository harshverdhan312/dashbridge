import 'dart:collection';
import 'dart:convert';

import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/core/utils/hmac_utils.dart';
import 'package:smart_connect/data/models/communication_message.dart';
import 'package:uuid/uuid.dart';

class ProtocolRouter {
  ProtocolRouter({
    required this.localRole,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final DeviceRole localRole;
  final Uuid _uuid;

  int _sequenceCounter = 0;
  final ListQueue<String> _recentMessageIds = ListQueue<String>();
  final Set<String> _recentMessageIdSet = <String>{};

  String? sessionAuthToken;

  CommunicationMessage buildMessage({
    required MessageType type,
    required Map<String, dynamic> payload,
    bool ackRequired = false,
  }) {
    final seq = ++_sequenceCounter;
    final id = _uuid.v4();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final token = sessionAuthToken;

    final hmac = token != null && token.isNotEmpty
        ? HmacUtils.computeMessageHmac(
            secret: token,
            version: ProtocolConstants.protocolVersion,
            messageId: id,
            sequenceNumber: seq,
            messageType: type.wireValue,
            timestampMs: ts,
            payload: payload,
          )
        : null;

    return CommunicationMessage(
      version: ProtocolConstants.protocolVersion,
      messageId: id,
      sequenceNumber: seq,
      type: type,
      timestampMs: ts,
      sourceRole: localRole,
      ackRequired: ackRequired,
      hmac: hmac,
      payload: payload,
    );
  }

  String encodeMessage(CommunicationMessage message) {
    return jsonEncode(message.toJson());
  }

  /// Parses, validates, verifies HMAC (when authenticated), and checks duplicates.
  /// Returns `(message, isDuplicate)` or throws [FormatException] / [SecurityException].
  ({CommunicationMessage message, bool isDuplicate}) decodeAndValidate(
    String rawJson, {
    bool requireAuthHmac = false,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Root JSON payload must be an object');
    }
    final message = CommunicationMessage.fromJson(decoded);

    if (requireAuthHmac &&
        message.type != MessageType.deviceConnected &&
        message.type != MessageType.error) {
      final token = sessionAuthToken;
      if (token == null || token.isEmpty) {
        throw const FormatException('Missing session auth token');
      }
      final valid = HmacUtils.verifyMessageHmac(
        secret: token,
        expectedHmac: message.hmac,
        version: message.version,
        messageId: message.messageId,
        sequenceNumber: message.sequenceNumber,
        messageType: message.type.wireValue,
        timestampMs: message.timestampMs,
        payload: message.payload,
      );
      if (!valid) {
        throw const FormatException('Invalid message HMAC signature');
      }
    }

    final isDup = _recordAndCheckDuplicate(message.messageId);
    return (message: message, isDuplicate: isDup);
  }

  bool _recordAndCheckDuplicate(String messageId) {
    if (_recentMessageIdSet.contains(messageId)) {
      return true;
    }
    _recentMessageIdSet.add(messageId);
    _recentMessageIds.addLast(messageId);
    while (_recentMessageIds.length > ProtocolConstants.dedupCacheSize) {
      final evicted = _recentMessageIds.removeFirst();
      _recentMessageIdSet.remove(evicted);
    }
    return false;
  }

  void resetSession() {
    sessionAuthToken = null;
    _recentMessageIds.clear();
    _recentMessageIdSet.clear();
  }
}
