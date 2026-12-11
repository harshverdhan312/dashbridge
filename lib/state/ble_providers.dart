import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/constants/ble_constants.dart';
import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/connection_state.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/core/utils/hmac_utils.dart';
import 'package:smart_connect/data/models/call_models.dart';
import 'package:smart_connect/data/models/communication_message.dart';
import 'package:smart_connect/data/models/device_connection.dart';
import 'package:smart_connect/data/models/device_information.dart';
import 'package:smart_connect/data/models/discovered_device.dart';
import 'package:smart_connect/data/platform_bridges/ble_bridge.dart';
import 'package:smart_connect/data/storage/paired_device_dao.dart';
import 'package:smart_connect/data/storage/settings_dao.dart';
import 'package:smart_connect/domain/bluetooth/qr_pairing_payload.dart';
import 'package:smart_connect/domain/bluetooth/reconnect_backoff.dart';
import 'package:smart_connect/domain/protocol/protocol_router.dart';
import 'package:smart_connect/state/call_provider.dart';
import 'package:smart_connect/state/navigation_provider.dart';
import 'package:smart_connect/state/settings_provider.dart';

class BleLogEntry {
  const BleLogEntry({
    required this.timestampMs,
    required this.direction,
    required this.summary,
    required this.rawJson,
    this.isError = false,
  });

  final int timestampMs;
  final String direction; // 'TX' | 'RX' | 'SYS'
  final String summary;
  final String rawJson;
  final bool isError;
}

class PendingAck {
  PendingAck({
    required this.message,
    required this.attempts,
    required this.timer,
  });

  final CommunicationMessage message;
  int attempts;
  Timer timer;
}

final settingsDaoProvider = Provider<SettingsDao>((ref) => SettingsDao());
final pairedDeviceDaoProvider = Provider<PairedDeviceDao>((ref) => PairedDeviceDao());
final bleBridgeProvider = Provider<BleBridge>((ref) => BleBridge());
final bleMessageBusProvider = Provider<StreamController<CommunicationMessage>>((ref) {
  final controller = StreamController<CommunicationMessage>.broadcast();
  ref.onDispose(controller.close);
  return controller;
});

class RoleState {
  const RoleState({
    required this.role,
    required this.localDeviceId,
    required this.deviceName,
    required this.isLoaded,
  });

  final DeviceRole role;
  final String localDeviceId;
  final String deviceName;
  final bool isLoaded;

  RoleState copyWith({
    DeviceRole? role,
    String? localDeviceId,
    String? deviceName,
    bool? isLoaded,
  }) {
    return RoleState(
      role: role ?? this.role,
      localDeviceId: localDeviceId ?? this.localDeviceId,
      deviceName: deviceName ?? this.deviceName,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}

class RoleNotifier extends Notifier<RoleState> {
  @override
  RoleState build() {
    _hydrate();
    return const RoleState(
      role: DeviceRole.unassigned,
      localDeviceId: '',
      deviceName: 'SmartConnect Phone',
      isLoaded: false,
    );
  }

  Future<void> _hydrate() async {
    final dao = ref.read(settingsDaoProvider);
    final role = await dao.getRole();
    final deviceId = await dao.getOrCreateLocalDeviceId();
    final name = await dao.getDeviceName();
    state = RoleState(
      role: role,
      localDeviceId: deviceId,
      deviceName: name,
      isLoaded: true,
    );
  }

  Future<void> selectRole(DeviceRole role, {String? deviceName}) async {
    final dao = ref.read(settingsDaoProvider);
    await dao.saveRole(role);
    var resolvedName = state.deviceName;
    if (deviceName != null && deviceName.trim().isNotEmpty) {
      resolvedName = deviceName.trim();
      await dao.saveDeviceName(resolvedName);
    }
    state = state.copyWith(role: role, deviceName: resolvedName, isLoaded: true);
  }

  Future<void> resetRole() async {
    await ref.read(bleConnectionProvider.notifier).disconnect();
    final dao = ref.read(settingsDaoProvider);
    await dao.saveRole(DeviceRole.unassigned);
    state = state.copyWith(role: DeviceRole.unassigned);
  }
}

final roleProvider = NotifierProvider<RoleNotifier, RoleState>(RoleNotifier.new);

class DiscoveredDevicesNotifier extends Notifier<List<DiscoveredDevice>> {
  @override
  List<DiscoveredDevice> build() => const <DiscoveredDevice>[];

  void clear() => state = const <DiscoveredDevice>[];

  void upsert(DiscoveredDevice device) {
    final next = <DiscoveredDevice>[
      for (final existing in state)
        if (existing.address != device.address) existing,
      device,
    ]..sort((a, b) => b.rssi.compareTo(a.rssi));
    state = next;
  }
}

final discoveredDevicesProvider =
    NotifierProvider<DiscoveredDevicesNotifier, List<DiscoveredDevice>>(
  DiscoveredDevicesNotifier.new,
);

class MessageLogNotifier extends Notifier<List<BleLogEntry>> {
  @override
  List<BleLogEntry> build() => const <BleLogEntry>[];

  void add(BleLogEntry entry) {
    final updated = <BleLogEntry>[entry, ...state];
    if (updated.length > 120) {
      updated.removeRange(120, updated.length);
    }
    state = updated;
  }

  void clear() => state = const <BleLogEntry>[];
}

final messageLogProvider =
    NotifierProvider<MessageLogNotifier, List<BleLogEntry>>(
  MessageLogNotifier.new,
);

class PairingPinNotifier extends Notifier<String> {
  @override
  String build() => HmacUtils.generateSixDigitPin();

  void regenerate() => state = HmacUtils.generateSixDigitPin();

  void setPin(String pin) => state = pin;
}

final pairingPinProvider =
    NotifierProvider<PairingPinNotifier, String>(PairingPinNotifier.new);

class SecondaryQrSecretNotifier extends Notifier<String> {
  @override
  String build() => HmacUtils.generatePairingSecret();

  void regenerate() => state = HmacUtils.generatePairingSecret();
}

final secondaryQrSecretProvider =
    NotifierProvider<SecondaryQrSecretNotifier, String>(
  SecondaryQrSecretNotifier.new,
);

class PendingQrPairNotifier extends Notifier<QrPairingPayload?> {
  @override
  QrPairingPayload? build() => null;

  void setPending(QrPairingPayload? payload) => state = payload;
}

final pendingQrPairProvider =
    NotifierProvider<PendingQrPairNotifier, QrPairingPayload?>(
  PendingQrPairNotifier.new,
);

class PairedDeviceNotifier extends Notifier<DeviceInformation?> {
  @override
  DeviceInformation? build() {
    Future.microtask(refresh);
    return null;
  }

  Future<void> refresh() async {
    state = await ref.read(pairedDeviceDaoProvider).getLatestPairedDevice();
  }

  Future<void> unpair() async {
    await ref.read(bleConnectionProvider.notifier).disconnect();
    await ref.read(pairedDeviceDaoProvider).clearAll();
    ref.read(secondaryQrSecretProvider.notifier).regenerate();
    state = null;
  }
}

final pairedDeviceProvider =
    NotifierProvider<PairedDeviceNotifier, DeviceInformation?>(
  PairedDeviceNotifier.new,
);

class BleConnectionNotifier extends Notifier<DeviceConnection> {
  StreamSubscription<Map<String, dynamic>>? _eventSub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  ProtocolRouter? _router;
  final Map<String, PendingAck> _pendingAcks = <String, PendingAck>{};

  String? _pendingPinForSecondary;
  String? _pendingQrSecretForSecondary;
  String? _savedTokenForReconnect;
  bool _qrAutoConnectArmed = false;
  bool _manualDisconnect = false;
  bool _isAutoConnecting = false;
  int _lastInboundAtMs = 0;

  @override
  DeviceConnection build() {
    final roleState = ref.watch(roleProvider);
    _router = ProtocolRouter(localRole: roleState.role);

    _eventSub?.cancel();
    _eventSub = ref.read(bleBridgeProvider).events.listen(_handleNativeEvent);

    ref.onDispose(() {
      _eventSub?.cancel();
      _stopHeartbeat();
      _cancelReconnectTimer();
      _clearPendingAcks();
    });

    if (roleState.isLoaded && roleState.role != DeviceRole.unassigned) {
      Future.microtask(() => refreshEnvironment(roleState.role));
    }

    return const DeviceConnection();
  }

  Future<void> refreshEnvironment(DeviceRole role) async {
    final bridge = ref.read(bleBridgeProvider);
    final init = await bridge.initializeBluetooth(role);
    final perms = await bridge.checkPermissions(role);
    state = state.copyWith(
      bluetoothSupported: init.isSupported,
      bluetoothEnabled: init.isEnabled,
      canAdvertise: init.canAdvertise,
      permissionsGranted: perms.allGranted,
    );

    if (init.isEnabled && perms.allGranted) {
      await _tryAutoStartForRole(role);
    }
  }

  Future<void> _tryAutoStartForRole(DeviceRole role) async {
    if (_manualDisconnect) return;
    final saved = await ref.read(pairedDeviceDaoProvider).getLatestPairedDevice();

    if (role == DeviceRole.primary) {
      final hasPendingQr = ref.read(pendingQrPairProvider) != null;
      if ((saved != null || hasPendingQr) &&
          state.state == BleConnectionState.disconnected) {
        await startPrimaryAdvertising();
      }
      return;
    }

    if (role == DeviceRole.secondary) {
      if (saved != null &&
          ref.read(settingsProvider).autoReconnectEnabled &&
          state.state == BleConnectionState.disconnected) {
        _logSystem('Paired Primary found (${saved.displayName}) — auto-scanning...');
        await startSecondaryScan(armQrAutoConnect: false);
      } else if (saved == null &&
          state.state == BleConnectionState.disconnected) {
        // First-time QR pairing mode: auto-scan while displaying QR code.
        await startSecondaryScan(armQrAutoConnect: true);
      }
    }
  }

  Future<bool> requestPermissions() async {
    final role = ref.read(roleProvider).role;
    final bridge = ref.read(bleBridgeProvider);
    final perms = await bridge.requestPermissions(role);
    state = state.copyWith(
      permissionsGranted: perms.allGranted,
      lastError: perms.allGranted
          ? null
          : 'Denied permissions: ${perms.deniedPermissions.join(', ')}',
      clearError: perms.allGranted,
    );
    if (!perms.allGranted && perms.permanentlyDenied.isNotEmpty) {
      await bridge.openAppSettings();
    }
    await refreshEnvironment(role);
    return perms.allGranted;
  }

  Future<void> authorizeQrPairing(QrPairingPayload qr) async {
    _manualDisconnect = false;
    ref.read(pendingQrPairProvider.notifier).setPending(qr);
    _logSystem(
        'QR scanned for ${qr.secondaryName}. Starting BLE server for handshake...');
    await startPrimaryAdvertising();
  }

  Future<void> startPrimaryAdvertising() async {
    _manualDisconnect = false;
    final roleState = ref.read(roleProvider);
    final bridge = ref.read(bleBridgeProvider);
    final deviceIdHash = HmacUtils.deviceIdHashHex(roleState.localDeviceId);
    final ok = await bridge.startAdvertising(
      deviceName: roleState.deviceName,
      deviceIdHash: deviceIdHash,
      deviceInfoJson: jsonEncode(<String, dynamic>{
        'protocolVersion': ProtocolConstants.protocolVersion,
        'deviceId': roleState.localDeviceId,
        'deviceName': roleState.deviceName,
        'deviceIdHash': deviceIdHash,
        'role': 'primary',
      }),
    );
    if (ok) {
      _logSystem('Advertising Smart Connect GATT service (${roleState.deviceName})');
    }
  }

  Future<void> startSecondaryScan({bool armQrAutoConnect = false}) async {
    _qrAutoConnectArmed = armQrAutoConnect;
    _isAutoConnecting = false;
    ref.read(discoveredDevicesProvider.notifier).clear();
    final started = await ref.read(bleBridgeProvider).startScan();
    if (started) {
      _logSystem(
        armQrAutoConnect
            ? 'Waiting for Primary to scan QR code...'
            : 'Scanning for paired Primary...',
      );
    }
  }

  Future<void> stopSecondaryScan() async {
    _qrAutoConnectArmed = false;
    await ref.read(bleBridgeProvider).stopScan();
    if (state.state == BleConnectionState.scanning) {
      state = state.copyWith(state: BleConnectionState.disconnected);
    }
  }

  Future<void> connectToPrimary({
    required DiscoveredDevice device,
    String? pin,
    String? qrSecret,
    String? savedToken,
  }) async {
    _cancelReconnectTimer();
    _manualDisconnect = false;
    _pendingPinForSecondary = pin?.trim();
    _pendingQrSecretForSecondary = qrSecret?.trim();
    _savedTokenForReconnect = savedToken;

    state = state.copyWith(
      state: BleConnectionState.connecting,
      peerAddress: device.address,
      peerName: device.name,
      reconnectAttempts: 0,
      clearError: true,
    );
    _logSystem('Connecting to ${device.name} (${device.address})...');
    await ref.read(bleBridgeProvider).connectToDevice(device.address);
  }

  Future<void> reconnectSavedDevice() async {
    _manualDisconnect = false;
    _cancelReconnectTimer();
    final saved = await ref.read(pairedDeviceDaoProvider).getLatestPairedDevice();
    if (saved == null) {
      _logSystem('No saved paired device found.', isError: true);
      return;
    }
    _logSystem('Scanning for ${saved.displayName} (MAC-rotation safe)...');
    await startSecondaryScan(armQrAutoConnect: false);
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    _qrAutoConnectArmed = false;
    _isAutoConnecting = false;
    _cancelReconnectTimer();
    if (state.isAuthenticated) {
      await sendProtocolMessage(
        type: MessageType.deviceDisconnected,
        payload: <String, dynamic>{'reason': 'USER_INITIATED'},
        ackRequired: false,
      );
    }
    _stopHeartbeat();
    _clearPendingAcks();
    _router?.resetSession();
    await ref.read(bleBridgeProvider).disconnect();
    state = state.copyWith(
      state: BleConnectionState.disconnected,
      isAuthenticated: false,
      negotiatedMtu: BleConstants.defaultMtu,
      reconnectAttempts: 0,
      clearPeer: true,
      clearError: true,
    );
    _logSystem('Disconnected BLE session');
  }

  Future<bool> sendEchoTest(String text) async {
    return sendProtocolMessage(
      type: MessageType.echoTest,
      payload: <String, dynamic>{
        'text': text,
        'sentAtMs': DateTime.now().millisecondsSinceEpoch,
      },
      ackRequired: true,
    );
  }

  Future<bool> sendChunkedStressTest({int sizeBytes = 1500}) async {
    final filler = List<String>.filled((sizeBytes / 10).ceil(), '0123456789')
        .join()
        .substring(0, sizeBytes);
    return sendProtocolMessage(
      type: MessageType.echoTest,
      payload: <String, dynamic>{
        'text': 'CHUNK_TEST_$sizeBytes',
        'blob': filler,
      },
      ackRequired: true,
    );
  }

  Future<bool> sendProtocolMessage({
    required MessageType type,
    required Map<String, dynamic> payload,
    bool ackRequired = true,
  }) async {
    final router = _router;
    if (router == null) return false;
    final message = router.buildMessage(
      type: type,
      payload: payload,
      ackRequired: ackRequired,
    );
    final rawJson = router.encodeMessage(message);
    final sent = await ref.read(bleBridgeProvider).sendPayload(rawJson);

    ref.read(messageLogProvider.notifier).add(
          BleLogEntry(
            timestampMs: message.timestampMs,
            direction: 'TX',
            summary:
                '${message.type.wireValue} (${rawJson.length}B, seq=${message.sequenceNumber})',
            rawJson: rawJson,
            isError: !sent,
          ),
        );

    if (sent && ackRequired) {
      _trackPendingAck(message);
    }
    return sent;
  }

  void _handleNativeEvent(Map<String, dynamic> event) {
    final eventType = event['event'] as String?;
    switch (eventType) {
      case 'bluetoothState':
        final enabled = event['isEnabled'] == true;
        state = state.copyWith(bluetoothEnabled: enabled);
        if (!enabled) {
          _stopHeartbeat();
          _cancelReconnectTimer();
          _clearPendingAcks();
          _isAutoConnecting = false;
          state = state.copyWith(
            state: BleConnectionState.disconnected,
            isAuthenticated: false,
            clearPeer: true,
          );
          _logSystem('Bluetooth radio turned off', isError: true);
        } else {
          _manualDisconnect = false;
          _tryAutoStartForRole(ref.read(roleProvider).role);
        }
        break;

      case 'deviceDiscovered':
        final discovered = DiscoveredDevice(
          address: event['address'] as String? ?? '',
          name: event['name'] as String? ?? 'Unknown',
          rssi: (event['rssi'] as num?)?.toInt() ?? -99,
          seenAtMs: DateTime.now().millisecondsSinceEpoch,
          deviceIdHash: event['deviceIdHash'] as String?,
        );
        ref.read(discoveredDevicesProvider.notifier).upsert(discovered);
        _maybeAutoConnectDiscovered(discovered);
        break;

      case 'mtuChanged':
        final mtu = (event['mtu'] as num?)?.toInt() ?? BleConstants.defaultMtu;
        state = state.copyWith(negotiatedMtu: mtu);
        _logSystem('Negotiated BLE MTU: $mtu bytes');
        break;

      case 'connectionState':
        _handleConnectionStateEvent(event);
        break;

      case 'messageReceived':
        final payload = event['payload'] as String?;
        if (payload != null) {
          _lastInboundAtMs = DateTime.now().millisecondsSinceEpoch;
          _handleInboundJson(payload);
        }
        break;

      case 'error':
        final code = event['code'] as String? ?? 'BLE_ERROR';
        final msg = event['message'] as String? ?? 'Unknown error';
        _isAutoConnecting = false;
        state = state.copyWith(lastError: '$code: $msg');
        _logSystem('$code: $msg', isError: true);
        break;
    }
  }

  Future<void> _maybeAutoConnectDiscovered(DiscoveredDevice device) async {
    if (ref.read(roleProvider).role != DeviceRole.secondary) return;
    if (_manualDisconnect || _isAutoConnecting || state.state.isLinkActive) {
      return;
    }

    final saved = await ref.read(pairedDeviceDaoProvider).getLatestPairedDevice();
    if (saved != null && ref.read(settingsProvider).autoReconnectEnabled) {
      final expectedHash = HmacUtils.deviceIdHashHex(saved.deviceId);
      final matchesHash =
          device.deviceIdHash != null && device.deviceIdHash == expectedHash;
      final matchesFallbackMac = device.deviceIdHash == null &&
          device.address == saved.bluetoothAddress;
      if (matchesHash || matchesFallbackMac) {
        _isAutoConnecting = true;
        await connectToPrimary(
          device: device,
          savedToken: saved.authToken,
        );
      }
      return;
    }

    if (saved == null && _qrAutoConnectArmed) {
      _isAutoConnecting = true;
      final qrSecret = ref.read(secondaryQrSecretProvider);
      await connectToPrimary(
        device: device,
        qrSecret: qrSecret,
      );
    }
  }

  void _handleConnectionStateEvent(Map<String, dynamic> event) {
    final nextState = BleConnectionState.fromWire(event['state'] as String?);
    final mtu = (event['mtu'] as num?)?.toInt() ?? state.negotiatedMtu;
    final address = event['deviceAddress'] as String?;
    final name = event['deviceName'] as String?;

    if (nextState == BleConnectionState.disconnected ||
        nextState == BleConnectionState.advertising) {
      _stopHeartbeat();
      _clearPendingAcks();
      _router?.resetSession();
      _isAutoConnecting = false;

      final role = ref.read(roleProvider).role;
      final saved = ref.read(pairedDeviceProvider);
      final shouldReconnect = role == DeviceRole.secondary &&
          !_manualDisconnect &&
          state.bluetoothEnabled &&
          ref.read(settingsProvider).autoReconnectEnabled &&
          (saved != null || _qrAutoConnectArmed);

      state = state.copyWith(
        state: shouldReconnect ? BleConnectionState.reconnecting : nextState,
        isAuthenticated: false,
        negotiatedMtu: BleConstants.defaultMtu,
        clearPeer: !shouldReconnect,
      );

      if (shouldReconnect) {
        _scheduleReconnect();
      }
      return;
    }

    if (nextState == BleConnectionState.connected) {
      _cancelReconnectTimer();
      _isAutoConnecting = false;
      state = state.copyWith(
        state: BleConnectionState.authenticating,
        peerAddress: address ?? state.peerAddress,
        peerName: name ?? state.peerName,
        negotiatedMtu: mtu,
        reconnectAttempts: 0,
        clearError: true,
      );
      if (ref.read(roleProvider).role == DeviceRole.secondary) {
        _sendSecondaryHandshake();
      }
      return;
    }

    state = state.copyWith(
      state: nextState,
      peerAddress: address ?? state.peerAddress,
      peerName: name ?? state.peerName,
      negotiatedMtu: mtu,
    );
  }

  void _scheduleReconnect() {
    if (_reconnectTimer != null && _reconnectTimer!.isActive) return;

    final nextAttempt = state.reconnectAttempts + 1;
    final delay = ReconnectBackoffScheduler.delayForAttempt(nextAttempt);
    state = state.copyWith(
      state: BleConnectionState.reconnecting,
      reconnectAttempts: nextAttempt,
    );
    _logSystem(
        'Scheduling MAC-safe reconnect scan #$nextAttempt in ${delay.inSeconds}s...');

    _reconnectTimer = Timer(delay, () async {
      if (_manualDisconnect || !state.bluetoothEnabled) return;
      final hasSaved =
          await ref.read(pairedDeviceDaoProvider).getLatestPairedDevice() !=
              null;
      await startSecondaryScan(armQrAutoConnect: !hasSaved && _qrAutoConnectArmed);
    });
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> _sendSecondaryHandshake() async {
    final roleState = ref.read(roleProvider);
    final savedDevice =
        await ref.read(pairedDeviceDaoProvider).getLatestPairedDevice();
    final qrSecret = _pendingQrSecretForSecondary;
    final pin = _pendingPinForSecondary;

    final String token;
    if (qrSecret != null && qrSecret.isNotEmpty) {
      token = HmacUtils.deriveSessionToken(
        pin: qrSecret,
        salt: BleConstants.serviceUuid,
      );
    } else if (pin != null && pin.isNotEmpty) {
      token = HmacUtils.deriveSessionToken(
        pin: pin,
        salt: BleConstants.serviceUuid,
      );
    } else {
      token = _savedTokenForReconnect ?? savedDevice?.authToken ?? '';
    }

    _router?.sessionAuthToken = token;

    await sendProtocolMessage(
      type: MessageType.deviceConnected,
      payload: <String, dynamic>{
        'deviceId': roleState.localDeviceId,
        'deviceName': roleState.deviceName,
        'role': 'secondary',
        if (qrSecret != null && qrSecret.isNotEmpty) 'qrSecret': qrSecret,
        if (pin != null && pin.isNotEmpty) 'pin': pin,
        if ((qrSecret == null || qrSecret.isEmpty) &&
            (pin == null || pin.isEmpty))
          'tokenProof': token.isNotEmpty ? token.substring(0, 16) : '',
        'negotiatedMtu': state.negotiatedMtu,
      },
      ackRequired: true,
    );
  }

  void _handleInboundJson(String rawJson) {
    final router = _router;
    if (router == null) return;

    try {
      final decoded = router.decodeAndValidate(
        rawJson,
        requireAuthHmac: state.isAuthenticated,
      );
      final msg = decoded.message;

      if (decoded.isDuplicate) {
        if (msg.ackRequired) {
          _sendAck(msg.messageId);
        }
        return;
      }

      ref.read(messageLogProvider.notifier).add(
            BleLogEntry(
              timestampMs: msg.timestampMs,
              direction: 'RX',
              summary:
                  '${msg.type.wireValue} (${rawJson.length}B, seq=${msg.sequenceNumber})',
              rawJson: rawJson,
            ),
          );

      if (msg.ackRequired && msg.type != MessageType.deviceConnected) {
        _sendAck(msg.messageId);
      }

      switch (msg.type) {
        case MessageType.deviceConnected:
          _handleHandshakeInbound(msg);
          break;
        case MessageType.ack:
          final ackId = msg.payload['ackMessageId'] as String?;
          if (ackId != null) {
            final pending = _pendingAcks.remove(ackId);
            pending?.timer.cancel();
            if (pending?.message.type == MessageType.deviceConnected &&
                ref.read(roleProvider).role == DeviceRole.secondary) {
              _completeAuthentication(
                peerDeviceId:
                    msg.payload['peerDeviceId'] as String? ?? 'primary',
                peerName: msg.payload['peerDeviceName'] as String? ??
                    state.peerName ??
                    'Primary Controller',
              );
            }
          }
          break;
        case MessageType.heartbeat:
          state = state.copyWith(
            lastHeartbeatAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          break;
        case MessageType.syncRequest:
          if (ref.read(roleProvider).role == DeviceRole.primary) {
            _sendSyncResponse();
          }
          break;
        case MessageType.syncResponse:
          if (ref.read(roleProvider).role == DeviceRole.secondary) {
            _applySyncResponse(msg.payload);
          }
          break;
        case MessageType.deviceDisconnected:
          _manualDisconnect = true;
          _logSystem('Peer sent DEVICE_DISCONNECTED');
          break;
        case MessageType.error:
          final errMsg =
              msg.payload['message'] as String? ?? 'Peer rejected message';
          state = state.copyWith(lastError: errMsg);
          _logSystem('PEER ERROR: $errMsg', isError: true);
          break;
        default:
          ref.read(bleMessageBusProvider).add(msg);
          break;
      }
    } catch (e) {
      _logSystem('Invalid inbound packet: $e', isError: true);
    }
  }

  Future<void> _handleHandshakeInbound(CommunicationMessage msg) async {
    if (ref.read(roleProvider).role != DeviceRole.primary) return;

    final receivedQrSecret = msg.payload['qrSecret'] as String?;
    final receivedDeviceId = msg.payload['deviceId'] as String?;
    final receivedPin = msg.payload['pin'] as String?;
    final receivedProof = msg.payload['tokenProof'] as String?;

    final pendingQr = ref.read(pendingQrPairProvider);
    final expectedPin = ref.read(pairingPinProvider);
    final savedPeer =
        await ref.read(pairedDeviceDaoProvider).getLatestPairedDevice();

    String? resolvedToken;
    if (pendingQr != null &&
        receivedQrSecret != null &&
        receivedQrSecret == pendingQr.pairingSecret &&
        (receivedDeviceId == null ||
            receivedDeviceId == pendingQr.secondaryDeviceId)) {
      resolvedToken = HmacUtils.deriveSessionToken(
        pin: pendingQr.pairingSecret,
        salt: BleConstants.serviceUuid,
      );
      ref.read(pendingQrPairProvider.notifier).setPending(null);
    } else if (receivedPin != null && receivedPin == expectedPin) {
      resolvedToken = HmacUtils.deriveSessionToken(
        pin: expectedPin,
        salt: BleConstants.serviceUuid,
      );
    } else if (receivedProof != null &&
        savedPeer?.authToken != null &&
        savedPeer!.authToken!.startsWith(receivedProof)) {
      resolvedToken = savedPeer.authToken;
    }

    if (resolvedToken == null) {
      await sendProtocolMessage(
        type: MessageType.error,
        payload: <String, dynamic>{
          'refMessageId': msg.messageId,
          'errorCode': 'AUTH_MISMATCH',
          'message': 'QR secret, PIN, or paired token did not match.',
        },
        ackRequired: false,
      );
      _logSystem('Rejected pairing attempt: credential mismatch', isError: true);
      return;
    }

    _router?.sessionAuthToken = resolvedToken;

    final roleState = ref.read(roleProvider);
    await sendProtocolMessage(
      type: MessageType.ack,
      payload: <String, dynamic>{
        'ackMessageId': msg.messageId,
        'status': 'OK',
        'peerDeviceId': roleState.localDeviceId,
        'peerDeviceName': roleState.deviceName,
      },
      ackRequired: false,
    );

    await _completeAuthentication(
      peerDeviceId: receivedDeviceId ?? 'secondary',
      peerName: msg.payload['deviceName'] as String? ?? 'Secondary Display',
    );
  }

  Future<void> _completeAuthentication({
    required String peerDeviceId,
    required String peerName,
  }) async {
    _lastInboundAtMs = DateTime.now().millisecondsSinceEpoch;
    _savedTokenForReconnect = _router?.sessionAuthToken;
    _qrAutoConnectArmed = false;

    state = state.copyWith(
      state: BleConnectionState.connected,
      isAuthenticated: true,
      peerDeviceId: peerDeviceId,
      peerName: peerName,
      lastHeartbeatAtMs: _lastInboundAtMs,
      reconnectAttempts: 0,
      clearError: true,
    );

    final pairedRole = ref.read(roleProvider).role == DeviceRole.primary
        ? DeviceRole.secondary
        : DeviceRole.primary;

    await ref.read(pairedDeviceDaoProvider).savePairedDevice(
          DeviceInformation(
            deviceId: peerDeviceId,
            displayName: peerName,
            bluetoothAddress: state.peerAddress ?? '',
            role: pairedRole,
            authToken: _router?.sessionAuthToken,
            pairedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
    await ref.read(pairedDeviceProvider.notifier).refresh();

    _startHeartbeat();
    _logSystem(
        'Authenticated session established with $peerName (MTU ${state.negotiatedMtu})');

    if (ref.read(roleProvider).role == DeviceRole.secondary) {
      await sendProtocolMessage(
        type: MessageType.syncRequest,
        payload: <String, dynamic>{
          'requestedAtMs': DateTime.now().millisecondsSinceEpoch,
        },
        ackRequired: false,
      );
    }
  }

  Future<void> _sendSyncResponse() async {
    final navSession = ref.read(navigationProvider).session;
    final callSession = ref.read(callProvider).activeSession;

    Map<String, dynamic>? navPayload;
    if (navSession != null && navSession.status.isActive) {
      navPayload = <String, dynamic>{
        'sessionId': navSession.sessionId,
        'destinationName': navSession.destination.name,
        'formattedAddress': navSession.destination.formattedAddress,
        'latitude': navSession.destination.latitude,
        'longitude': navSession.destination.longitude,
        'placeId': navSession.destination.placeId,
      };
    }

    Map<String, dynamic>? callPayload;
    if (callSession != null && callSession.state.isOngoing) {
      callPayload = <String, dynamic>{
        'callSessionId': callSession.callSessionId,
        'callerName': callSession.callerName,
        'phoneNumber': callSession.phoneNumber,
        'state': callSession.state.wireValue,
        'canAnswerRemotely': callSession.canAnswerRemotely,
        'startedAtMs': callSession.startedAtMs,
      };
    }

    await sendProtocolMessage(
      type: MessageType.syncResponse,
      payload: <String, dynamic>{
        'navigation': navPayload,
        'call': callPayload,
      },
      ackRequired: true,
    );
  }

  Future<void> _applySyncResponse(Map<String, dynamic> payload) async {
    final navRaw = payload['navigation'];
    final navMap = navRaw is Map ? Map<String, dynamic>.from(navRaw) : null;
    await ref.read(navigationProvider.notifier).applySyncedNavigation(navMap);

    final callRaw = payload['call'];
    if (callRaw is Map) {
      final map = Map<String, dynamic>.from(callRaw);
      ref.read(callProvider.notifier).applySyncedCallSession(
            CallSession(
              callSessionId: map['callSessionId'] as String? ?? 'call-sync',
              callerName: map['callerName'] as String?,
              phoneNumber: map['phoneNumber'] as String?,
              state: CallState.fromWire(map['state'] as String?),
              canAnswerRemotely: map['canAnswerRemotely'] != false,
              startedAtMs: (map['startedAtMs'] as num?)?.toInt(),
            ),
          );
    } else {
      ref.read(callProvider.notifier).applySyncedCallSession(null);
    }
    _logSystem('Synchronized Navigation & Call state with Primary');
  }

  Future<void> _sendAck(String ackMessageId) async {
    await sendProtocolMessage(
      type: MessageType.ack,
      payload: <String, dynamic>{
        'ackMessageId': ackMessageId,
        'status': 'OK',
      },
      ackRequired: false,
    );
  }

  void _trackPendingAck(CommunicationMessage message) {
    _pendingAcks[message.messageId]?.timer.cancel();
    _pendingAcks[message.messageId] = PendingAck(
      message: message,
      attempts: 1,
      timer: Timer(BleConstants.ackTimeout, () => _onAckTimeout(message.messageId)),
    );
  }

  Future<void> _onAckTimeout(String messageId) async {
    final pending = _pendingAcks[messageId];
    if (pending == null) return;

    if (pending.attempts > BleConstants.maxAckRetries ||
        !state.state.isLinkActive) {
      _pendingAcks.remove(messageId);
      _logSystem('ACK timeout for ${pending.message.type.wireValue}',
          isError: true);
      return;
    }

    pending.attempts++;
    final rawJson = _router?.encodeMessage(pending.message);
    if (rawJson != null) {
      await ref.read(bleBridgeProvider).sendPayload(rawJson);
      _logSystem(
          'Retrying ${pending.message.type.wireValue} (attempt ${pending.attempts})');
      pending.timer =
          Timer(BleConstants.ackTimeout, () => _onAckTimeout(messageId));
    }
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _heartbeatTimer = Timer.periodic(BleConstants.heartbeatInterval, (_) async {
      if (!state.isAuthenticated) return;

      final now = DateTime.now().millisecondsSinceEpoch;
      if (_lastInboundAtMs > 0 && now - _lastInboundAtMs > 30_000) {
        _logSystem('Heartbeat timeout (>30s silent). Restarting link...',
            isError: true);
        if (ref.read(roleProvider).role == DeviceRole.secondary &&
            !_manualDisconnect) {
          await ref.read(bleBridgeProvider).disconnect();
        }
        return;
      }

      await sendProtocolMessage(
        type: MessageType.heartbeat,
        payload: <String, dynamic>{'ts': now},
        ackRequired: false,
      );
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _clearPendingAcks() {
    for (final entry in _pendingAcks.values) {
      entry.timer.cancel();
    }
    _pendingAcks.clear();
  }

  void _logSystem(String message, {bool isError = false}) {
    ref.read(messageLogProvider.notifier).add(
          BleLogEntry(
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            direction: 'SYS',
            summary: message,
            rawJson: message,
            isError: isError,
          ),
        );
  }
}

final bleConnectionProvider =
    NotifierProvider<BleConnectionNotifier, DeviceConnection>(
  BleConnectionNotifier.new,
);
