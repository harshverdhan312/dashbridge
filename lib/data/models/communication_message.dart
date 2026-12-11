import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';

class CommunicationMessage {
  const CommunicationMessage({
    required this.version,
    required this.messageId,
    required this.sequenceNumber,
    required this.type,
    required this.timestampMs,
    required this.sourceRole,
    required this.ackRequired,
    required this.payload,
    this.hmac,
  });

  final int version;
  final String messageId;
  final int sequenceNumber;
  final MessageType type;
  final int timestampMs;
  final DeviceRole sourceRole;
  final bool ackRequired;
  final String? hmac;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'v': version,
      'id': messageId,
      'seq': sequenceNumber,
      'type': type.wireValue,
      'ts': timestampMs,
      'src': sourceRole.wireValue,
      'ackReq': ackRequired,
      if (hmac != null) 'hmac': hmac,
      'payload': payload,
    };
  }

  CommunicationMessage copyWith({
    String? hmac,
    bool? ackRequired,
    Map<String, dynamic>? payload,
  }) {
    return CommunicationMessage(
      version: version,
      messageId: messageId,
      sequenceNumber: sequenceNumber,
      type: type,
      timestampMs: timestampMs,
      sourceRole: sourceRole,
      ackRequired: ackRequired ?? this.ackRequired,
      hmac: hmac ?? this.hmac,
      payload: payload ?? this.payload,
    );
  }

  static CommunicationMessage fromJson(Map<String, dynamic> json) {
    final version = json['v'];
    final messageId = json['id'];
    final seq = json['seq'];
    final typeRaw = json['type'];
    final ts = json['ts'];
    final srcRaw = json['src'];
    final ackReq = json['ackReq'];
    final payload = json['payload'];

    if (version is! int || version != ProtocolConstants.protocolVersion) {
      throw FormatException('Unsupported protocol version: $version');
    }
    if (messageId is! String || messageId.isEmpty) {
      throw const FormatException('Missing or invalid message id');
    }
    if (seq is! int || seq < 0) {
      throw FormatException('Invalid sequence number: $seq');
    }
    final type = MessageType.fromWire(typeRaw is String ? typeRaw : null);
    if (type == null) {
      throw FormatException('Unknown message type: $typeRaw');
    }
    if (ts is! int) {
      throw FormatException('Invalid timestamp: $ts');
    }
    final sourceRole = DeviceRole.fromWire(srcRaw is String ? srcRaw : null);
    if (sourceRole == DeviceRole.unassigned) {
      throw FormatException('Invalid source role: $srcRaw');
    }
    if (payload is! Map) {
      throw const FormatException('Message payload must be a JSON object');
    }

    return CommunicationMessage(
      version: version,
      messageId: messageId,
      sequenceNumber: seq,
      type: type,
      timestampMs: ts,
      sourceRole: sourceRole,
      ackRequired: ackReq is bool ? ackReq : false,
      hmac: json['hmac'] is String ? json['hmac'] as String : null,
      payload: Map<String, dynamic>.from(payload),
    );
  }
}
