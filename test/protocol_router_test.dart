import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_connect/core/constants/ble_constants.dart';
import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/core/utils/hmac_utils.dart';
import 'package:smart_connect/domain/protocol/protocol_router.dart';

void main() {
  group('ProtocolRouter & HmacUtils', () {
    test('builds, signs, encodes, and verifies valid message', () {
      final token = HmacUtils.deriveSessionToken(
        pin: '123456',
        salt: BleConstants.serviceUuid,
      );
      final sender = ProtocolRouter(localRole: DeviceRole.primary)
        ..sessionAuthToken = token;
      final receiver = ProtocolRouter(localRole: DeviceRole.secondary)
        ..sessionAuthToken = token;

      final msg = sender.buildMessage(
        type: MessageType.navigationStart,
        payload: <String, dynamic>{
          'destinationName': 'PSIT Kanpur',
          'latitude': 26.449923,
          'longitude': 80.192481,
        },
        ackRequired: true,
      );

      final encoded = sender.encodeMessage(msg);
      final result = receiver.decodeAndValidate(encoded, requireAuthHmac: true);

      expect(result.isDuplicate, isFalse);
      expect(result.message.type, MessageType.navigationStart);
      expect(result.message.payload['destinationName'], 'PSIT Kanpur');
      expect(result.message.ackRequired, isTrue);
    });

    test('detects tampered HMAC payload', () {
      final token = HmacUtils.deriveSessionToken(
        pin: '654321',
        salt: BleConstants.serviceUuid,
      );
      final sender = ProtocolRouter(localRole: DeviceRole.primary)
        ..sessionAuthToken = token;
      final receiver = ProtocolRouter(localRole: DeviceRole.secondary)
        ..sessionAuthToken = token;

      final msg = sender.buildMessage(
        type: MessageType.echoTest,
        payload: <String, dynamic>{'text': 'original'},
      );
      final map = jsonDecode(sender.encodeMessage(msg)) as Map<String, dynamic>;
      (map['payload'] as Map<String, dynamic>)['text'] = 'tampered';

      expect(
        () => receiver.decodeAndValidate(
          jsonEncode(map),
          requireAuthHmac: true,
        ),
        throwsFormatException,
      );
    });

    test('suppresses duplicate messageId within dedup window', () {
      final sender = ProtocolRouter(localRole: DeviceRole.primary);
      final receiver = ProtocolRouter(localRole: DeviceRole.secondary);

      final msg = sender.buildMessage(
        type: MessageType.echoTest,
        payload: <String, dynamic>{'text': 'ping'},
      );
      final encoded = sender.encodeMessage(msg);

      final first = receiver.decodeAndValidate(encoded);
      final second = receiver.decodeAndValidate(encoded);

      expect(first.isDuplicate, isFalse);
      expect(second.isDuplicate, isTrue);
    });

    test('rejects unsupported protocol version', () {
      final receiver = ProtocolRouter(localRole: DeviceRole.secondary);
      final badJson = jsonEncode(<String, dynamic>{
        'v': 99,
        'id': 'abc',
        'seq': 1,
        'type': 'ECHO_TEST',
        'ts': 1000,
        'src': 'primary',
        'ackReq': false,
        'payload': <String, dynamic>{},
      });

      expect(() => receiver.decodeAndValidate(badJson), throwsFormatException);
    });
  });
}
