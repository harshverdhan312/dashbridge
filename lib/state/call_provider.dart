import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/data/models/call_models.dart';
import 'package:smart_connect/data/models/communication_message.dart';
import 'package:smart_connect/data/platform_bridges/call_bridge.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:uuid/uuid.dart';

final callBridgeProvider = Provider<CallBridge>((ref) => CallBridge());

class CallManagerState {
  const CallManagerState({
    this.permissions = const CallPermissionsStatus(),
    this.activeSession,
    this.lastDiagnosticMessage,
  });

  final CallPermissionsStatus permissions;
  final CallSession? activeSession;
  final String? lastDiagnosticMessage;

  CallManagerState copyWith({
    CallPermissionsStatus? permissions,
    CallSession? activeSession,
    bool clearSession = false,
    String? lastDiagnosticMessage,
  }) {
    return CallManagerState(
      permissions: permissions ?? this.permissions,
      activeSession:
          clearSession ? null : (activeSession ?? this.activeSession),
      lastDiagnosticMessage:
          lastDiagnosticMessage ?? this.lastDiagnosticMessage,
    );
  }
}

class CallNotifier extends Notifier<CallManagerState> {
  static const _uuid = Uuid();
  StreamSubscription<Map<String, dynamic>>? _nativeSub;
  StreamSubscription<CommunicationMessage>? _bleSub;
  Timer? _autoClearTimer;

  @override
  CallManagerState build() {
    final roleState = ref.watch(roleProvider);

    _nativeSub?.cancel();
    _nativeSub = ref.read(callBridgeProvider).events.listen(_onNativeCallEvent);

    _bleSub?.cancel();
    _bleSub = ref.read(bleMessageBusProvider).stream.listen(_onBleMessage);

    ref.onDispose(() {
      _nativeSub?.cancel();
      _bleSub?.cancel();
      _autoClearTimer?.cancel();
    });

    if (roleState.isLoaded && roleState.role == DeviceRole.primary) {
      Future.microtask(refreshPermissionsAndStart);
    }

    return const CallManagerState();
  }

  Future<void> refreshPermissionsAndStart() async {
    final bridge = ref.read(callBridgeProvider);
    final perms = await bridge.checkCallPermissions();
    if (perms.allRequiredGranted) {
      await bridge.startCallMonitoring();
    }
    state = state.copyWith(permissions: perms);
  }

  Future<void> requestPermissions() async {
    final bridge = ref.read(callBridgeProvider);
    final perms = await bridge.requestCallPermissions();
    if (perms.allRequiredGranted) {
      await bridge.startCallMonitoring();
    }
    state = state.copyWith(permissions: perms);
  }

  Future<void> requestDefaultDialerRole() async {
    final bridge = ref.read(callBridgeProvider);
    final granted = await bridge.requestDefaultDialer();
    final perms = await bridge.checkCallPermissions();
    state = state.copyWith(
      permissions: perms,
      lastDiagnosticMessage: granted
          ? 'Tier 2 Default Dialer role active (InCallService enabled).'
          : 'Default Dialer role declined; using Tier 1 TelecomManager.',
    );
  }

  Future<void> simulateIncomingCall() async {
    await ref.read(callBridgeProvider).emitSimulatedIncomingCall();
  }

  /// Secondary UI: taps Accept button on incoming call overlay.
  Future<void> acceptFromSecondary() async {
    final session = state.activeSession;
    if (session == null || session.state != CallState.ringing) return;

    state = state.copyWith(
      activeSession: session.copyWith(
        state: CallState.connecting,
        statusMessage: 'Connecting call on Primary...',
      ),
    );

    await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
      type: MessageType.callAccept,
      payload: <String, dynamic>{
        'callSessionId': session.callSessionId,
      },
      ackRequired: true,
    );
  }

  /// Secondary UI: taps Decline (when ringing) or End Call (when active).
  Future<void> declineOrEndFromSecondary() async {
    final session = state.activeSession;
    if (session == null) return;

    await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
      type: MessageType.callDecline,
      payload: <String, dynamic>{
        'callSessionId': session.callSessionId,
      },
      ackRequired: true,
    );

    _endLocalSession(reason: 'Declined / Ended from display');
  }

  void applySyncedCallSession(CallSession? synced) {
    _autoClearTimer?.cancel();
    if (synced == null || !synced.state.isOngoing) {
      state = state.copyWith(clearSession: true);
      return;
    }
    state = state.copyWith(activeSession: synced);
  }

  void _onNativeCallEvent(Map<String, dynamic> event) {
    if (ref.read(roleProvider).role != DeviceRole.primary) return;
    if (event['event'] != 'callStateChanged') return;

    final callStateStr = event['state'] as String?;
    final callState = CallState.fromWire(callStateStr);
    final number = event['phoneNumber'] as String?;
    final name = event['callerName'] as String?;
    final current = state.activeSession;

    if (callState == CallState.ringing) {
      final sessionId = current?.state == CallState.ringing
          ? current!.callSessionId
          : 'call-${_uuid.v4().substring(0, 8)}';
      final ringingSession = CallSession(
        callSessionId: sessionId,
        callerName: name ?? current?.callerName,
        phoneNumber: number ?? current?.phoneNumber,
        state: CallState.ringing,
        canAnswerRemotely: state.permissions.answerPhoneCalls ||
            state.permissions.isDefaultDialer,
      );
      state = state.copyWith(activeSession: ringingSession);

      if (ref.read(bleConnectionProvider).isAuthenticated) {
        ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
          type: MessageType.callIncoming,
          payload: <String, dynamic>{
            'callSessionId': ringingSession.callSessionId,
            'callerName': ringingSession.callerName,
            'phoneNumber': ringingSession.phoneNumber,
            'canAnswerRemotely': ringingSession.canAnswerRemotely,
          },
          ackRequired: true,
        );
      }
      return;
    }

    if (callState == CallState.active && current != null) {
      final active = current.copyWith(
        state: CallState.active,
        startedAtMs: current.startedAtMs ?? DateTime.now().millisecondsSinceEpoch,
        clearStatusMessage: true,
      );
      state = state.copyWith(activeSession: active);

      if (ref.read(bleConnectionProvider).isAuthenticated) {
        ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
          type: MessageType.callStatus,
          payload: <String, dynamic>{
            'callSessionId': active.callSessionId,
            'state': CallState.active.wireValue,
            'startedAtMs': active.startedAtMs,
          },
          ackRequired: true,
        );
      }
      return;
    }

    if (callState == CallState.ended && current != null) {
      if (ref.read(bleConnectionProvider).isAuthenticated) {
        ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
          type: MessageType.callEnded,
          payload: <String, dynamic>{
            'callSessionId': current.callSessionId,
            'reason': 'CALL_DISCONNECTED',
          },
          ackRequired: true,
        );
      }
      _endLocalSession(reason: 'Call ended');
    }
  }

  Future<void> _onBleMessage(CommunicationMessage msg) async {
    final role = ref.read(roleProvider).role;

    if (role == DeviceRole.primary) {
      if (msg.type == MessageType.callAccept) {
        await _executeAcceptOnPrimary(msg);
      } else if (msg.type == MessageType.callDecline) {
        await _executeDeclineOnPrimary(msg);
      }
      return;
    }

    if (role == DeviceRole.secondary) {
      switch (msg.type) {
        case MessageType.callIncoming:
          _autoClearTimer?.cancel();
          final p = msg.payload;
          state = state.copyWith(
            activeSession: CallSession(
              callSessionId: p['callSessionId'] as String? ?? 'call-remote',
              callerName: p['callerName'] as String?,
              phoneNumber: p['phoneNumber'] as String?,
              state: CallState.ringing,
              canAnswerRemotely: p['canAnswerRemotely'] != false,
            ),
          );
          break;
        case MessageType.callStatus:
          final current = state.activeSession;
          final p = msg.payload;
          if (current != null &&
              current.callSessionId == p['callSessionId']) {
            final nextState = CallState.fromWire(p['state'] as String?);
            state = state.copyWith(
              activeSession: current.copyWith(
                state: nextState,
                startedAtMs: (p['startedAtMs'] as num?)?.toInt() ??
                    DateTime.now().millisecondsSinceEpoch,
                statusMessage: p['statusMessage'] as String?,
              ),
            );
          }
          break;
        case MessageType.callEnded:
          _endLocalSession(
            reason: msg.payload['reason'] as String? ?? 'Call ended',
          );
          break;
        default:
          break;
      }
    }
  }

  Future<void> _executeAcceptOnPrimary(CommunicationMessage msg) async {
    final current = state.activeSession;
    final reqId = msg.payload['callSessionId'] as String?;
    if (current == null || (reqId != null && reqId != current.callSessionId)) {
      return;
    }

    final result = await ref.read(callBridgeProvider).acceptCall();
    state = state.copyWith(
      lastDiagnosticMessage: '${result.tier}: ${result.message}',
    );

    if (result.success) {
      final active = current.copyWith(
        state: CallState.active,
        startedAtMs: DateTime.now().millisecondsSinceEpoch,
        statusMessage: 'Audio routed via Primary / HFP Headset',
      );
      state = state.copyWith(activeSession: active);
      await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
        type: MessageType.callStatus,
        payload: <String, dynamic>{
          'callSessionId': active.callSessionId,
          'state': CallState.active.wireValue,
          'startedAtMs': active.startedAtMs,
          'statusMessage': active.statusMessage,
        },
        ackRequired: true,
      );
    } else {
      await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
        type: MessageType.callStatus,
        payload: <String, dynamic>{
          'callSessionId': current.callSessionId,
          'state': CallState.ringing.wireValue,
          'statusMessage':
              'OEM restricted remote answer — tap headset or Primary phone',
        },
        ackRequired: true,
      );
    }
  }

  Future<void> _executeDeclineOnPrimary(CommunicationMessage msg) async {
    final current = state.activeSession;
    final reqId = msg.payload['callSessionId'] as String?;
    if (current == null || (reqId != null && reqId != current.callSessionId)) {
      return;
    }

    final result = await ref.read(callBridgeProvider).declineCall();
    state = state.copyWith(
      lastDiagnosticMessage: '${result.tier}: ${result.message}',
    );
    await ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
      type: MessageType.callEnded,
      payload: <String, dynamic>{
        'callSessionId': current.callSessionId,
        'reason': result.success ? 'DECLINED' : 'DECLINE_ATTEMPTED',
      },
      ackRequired: true,
    );
    _endLocalSession(reason: result.message);
  }

  void _endLocalSession({required String reason}) {
    final current = state.activeSession;
    if (current == null) return;

    _autoClearTimer?.cancel();
    state = state.copyWith(
      activeSession: current.copyWith(
        state: CallState.ended,
        endedAtMs: DateTime.now().millisecondsSinceEpoch,
        endReason: reason,
      ),
    );
    _autoClearTimer = Timer(const Duration(seconds: 2), () {
      state = state.copyWith(clearSession: true);
    });
  }
}

final callProvider =
    NotifierProvider<CallNotifier, CallManagerState>(CallNotifier.new);
