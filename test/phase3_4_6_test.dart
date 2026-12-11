import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_connect/core/enums/dashboard_mode.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/core/utils/hmac_utils.dart';
import 'package:smart_connect/data/models/call_models.dart';
import 'package:smart_connect/data/models/device_status.dart';
import 'package:smart_connect/data/models/notification_data.dart';
import 'package:smart_connect/domain/bluetooth/qr_pairing_payload.dart';
import 'package:smart_connect/domain/bluetooth/reconnect_backoff.dart';
import 'package:smart_connect/presentation/secondary/vehicle_overlays.dart';

void main() {
  group('NotificationData & DeviceStatus models', () {
    test('serializes and deserializes NotificationData cleanly', () {
      const original = NotificationData(
        notificationKey: '0|com.whatsapp|1|null|100',
        packageName: 'com.whatsapp',
        appName: 'WhatsApp',
        title: 'Rohan Verma',
        body: 'Reached PSIT gate',
        senderName: 'Rohan Verma',
        postedAtMs: 1796917012800,
        isRedacted: false,
      );

      final roundTrip = NotificationData.fromMap(original.toProtocolPayload());
      expect(roundTrip.notificationKey, original.notificationKey);
      expect(roundTrip.appName, 'WhatsApp');
      expect(roundTrip.body, 'Reached PSIT gate');
      expect(roundTrip.isRedacted, isFalse);

      final dbTrip = NotificationData.fromDbMap(original.toDbMap());
      expect(dbTrip.packageName, 'com.whatsapp');
      expect(dbTrip.isDismissed, isFalse);
    });

    test('serializes DeviceStatus protocol payload', () {
      const status = DeviceStatus(
        role: DeviceRole.secondary,
        batteryPercent: 78,
        isCharging: true,
        temperatureC: 34.5,
        isGpsEnabled: true,
        isWifiConnected: true,
        hasValidatedInternet: true,
        activeDashboardMode: DashboardMode.motorcycle,
        reportedAtMs: 1796917012800,
      );

      final decoded = DeviceStatus.fromMap(status.toProtocolPayload());
      expect(decoded.role, DeviceRole.secondary);
      expect(decoded.batteryPercent, 78);
      expect(decoded.isCharging, isTrue);
      expect(decoded.activeDashboardMode, DashboardMode.motorcycle);
    });
  });

  group('CallModels & ReconnectBackoffScheduler', () {
    test('CallSession formats displayTitle fallback chain', () {
      const withName = CallSession(
        callSessionId: 'c1',
        callerName: 'Aarav Sharma',
        phoneNumber: '+919876543210',
        state: CallState.ringing,
      );
      const numberOnly = CallSession(
        callSessionId: 'c2',
        phoneNumber: '+919876543210',
        state: CallState.ringing,
      );
      const unknown = CallSession(
        callSessionId: 'c3',
        state: CallState.ringing,
      );

      expect(withName.displayTitle, 'Aarav Sharma');
      expect(numberOnly.displayTitle, '+919876543210');
      expect(unknown.displayTitle, 'Unknown Caller');
    });

    test('ReconnectBackoffScheduler caps at 30 seconds', () {
      expect(ReconnectBackoffScheduler.delayForAttempt(1).inSeconds, 1);
      expect(ReconnectBackoffScheduler.delayForAttempt(2).inSeconds, 2);
      expect(ReconnectBackoffScheduler.delayForAttempt(3).inSeconds, 4);
      expect(ReconnectBackoffScheduler.delayForAttempt(4).inSeconds, 8);
      expect(ReconnectBackoffScheduler.delayForAttempt(5).inSeconds, 15);
      expect(ReconnectBackoffScheduler.delayForAttempt(6).inSeconds, 30);
      expect(ReconnectBackoffScheduler.delayForAttempt(20).inSeconds, 30);
    });

    test('QrPairingPayload encodes and parses pairing URIs cleanly', () {
      const payload = QrPairingPayload(
        secondaryDeviceId: 'sec-123',
        secondaryName: 'Handlebar Tab',
        pairingSecret: 'ABCD1234EFGH5678',
      );
      final encoded = payload.toUriString();
      final decoded = QrPairingPayload.tryParse(encoded);

      expect(decoded, isNotNull);
      expect(decoded!.secondaryDeviceId, 'sec-123');
      expect(decoded.secondaryName, 'Handlebar Tab');
      expect(decoded.pairingSecret, 'ABCD1234EFGH5678');
      expect(QrPairingPayload.tryParse('https://example.com'), isNull);
    });

    test('deviceIdHashHex generates deterministic 8-char hex prefix', () {
      final hashA = HmacUtils.deviceIdHashHex('primary-uuid-1');
      final hashB = HmacUtils.deviceIdHashHex('primary-uuid-1');
      final hashC = HmacUtils.deviceIdHashHex('primary-uuid-2');

      expect(hashA, hasLength(8));
      expect(hashA, equals(hashB));
      expect(hashA, isNot(equals(hashC)));
    });
  });

  group('Vehicle Overlays Widget Tests', () {
    testWidgets('IncomingCallOverlay triggers Accept and Decline callbacks',
        (WidgetTester tester) async {
      var accepted = false;
      var declined = false;

      await tester.pumpWidget(
        MaterialApp(
          home: IncomingCallOverlay(
            session: const CallSession(
              callSessionId: 'call-test',
              callerName: 'Aarav Sharma',
              phoneNumber: '+919876543210',
              state: CallState.ringing,
            ),
            onAccept: () => accepted = true,
            onDecline: () => declined = true,
          ),
        ),
      );

      expect(find.text('Aarav Sharma'), findsOneWidget);
      expect(find.text('ACCEPT'), findsOneWidget);
      expect(find.text('DECLINE'), findsOneWidget);

      await tester.tap(find.text('ACCEPT'));
      expect(accepted, isTrue);

      await tester.tap(find.text('DECLINE'));
      expect(declined, isTrue);
    });

    testWidgets('NotificationBannerOverlay displays app, title, and body',
        (WidgetTester tester) async {
      var dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationBannerOverlay(
              notification: const NotificationData(
                notificationKey: 'k1',
                packageName: 'com.whatsapp',
                appName: 'WhatsApp',
                title: 'Rohan Verma',
                body: 'See you at PSIT!',
                postedAtMs: 1796917012800,
              ),
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.text('WHATSAPP'), findsOneWidget);
      expect(find.text('Rohan Verma'), findsOneWidget);
      expect(find.text('See you at PSIT!'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      expect(dismissed, isTrue);
    });
  });
}
