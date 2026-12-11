import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/constants/protocol_constants.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/data/models/communication_message.dart';
import 'package:smart_connect/data/models/notification_data.dart';
import 'package:smart_connect/data/platform_bridges/notification_bridge.dart';
import 'package:smart_connect/data/storage/notification_dao.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/settings_provider.dart';

final notificationBridgeProvider =
    Provider<NotificationBridge>((ref) => NotificationBridge());
final notificationDaoProvider =
    Provider<NotificationDao>((ref) => NotificationDao());

class NotificationState {
  const NotificationState({
    this.isListenerAccessGranted = false,
    this.allowedPackages = const <String>[],
    this.installedApps = const <InstalledAppInfo>[],
    this.activeBanner,
    this.history = const <NotificationData>[],
    this.unreadCount = 0,
  });

  final bool isListenerAccessGranted;
  final List<String> allowedPackages;
  final List<InstalledAppInfo> installedApps;
  final NotificationData? activeBanner;
  final List<NotificationData> history;
  final int unreadCount;

  NotificationState copyWith({
    bool? isListenerAccessGranted,
    List<String>? allowedPackages,
    List<InstalledAppInfo>? installedApps,
    NotificationData? activeBanner,
    bool clearActiveBanner = false,
    List<NotificationData>? history,
    int? unreadCount,
  }) {
    return NotificationState(
      isListenerAccessGranted:
          isListenerAccessGranted ?? this.isListenerAccessGranted,
      allowedPackages: allowedPackages ?? this.allowedPackages,
      installedApps: installedApps ?? this.installedApps,
      activeBanner:
          clearActiveBanner ? null : (activeBanner ?? this.activeBanner),
      history: history ?? this.history,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}

class NotificationNotifier extends Notifier<NotificationState> {
  StreamSubscription<Map<String, dynamic>>? _nativeSub;
  StreamSubscription<CommunicationMessage>? _bleSub;
  final ListQueue<NotificationData> _bannerQueue =
      ListQueue<NotificationData>();
  Timer? _bannerTimer;

  @override
  NotificationState build() {
    final roleState = ref.watch(roleProvider);

    _nativeSub?.cancel();
    _nativeSub =
        ref.read(notificationBridgeProvider).events.listen(_onNativeEvent);

    _bleSub?.cancel();
    _bleSub = ref.read(bleMessageBusProvider).stream.listen(_onBleMessage);

    ref.onDispose(() {
      _nativeSub?.cancel();
      _bleSub?.cancel();
      _bannerTimer?.cancel();
    });

    if (roleState.isLoaded && roleState.role != DeviceRole.unassigned) {
      Future.microtask(() => _hydrate(roleState.role));
    }

    return const NotificationState();
  }

  Future<void> _hydrate(DeviceRole role) async {
    if (role == DeviceRole.primary) {
      await refreshPrimaryPreferences();
    } else {
      final history = await ref.read(notificationDaoProvider).getHistory();
      state = state.copyWith(history: history);
    }
  }

  Future<void> refreshPrimaryPreferences() async {
    final bridge = ref.read(notificationBridgeProvider);
    final granted = await bridge.isNotificationAccessEnabled();
    final allowed = await bridge.getAllowedPackages();
    state = state.copyWith(
      isListenerAccessGranted: granted,
      allowedPackages: allowed,
    );
  }

  Future<void> loadInstalledApps() async {
    final apps = await ref.read(notificationBridgeProvider).getInstalledApps();
    state = state.copyWith(installedApps: apps);
  }

  Future<void> togglePackageAllowed(String packageName, bool allowed) async {
    final updated = Set<String>.from(state.allowedPackages);
    if (allowed) {
      updated.add(packageName);
    } else {
      updated.remove(packageName);
    }
    final list = updated.toList()..sort();
    state = state.copyWith(allowedPackages: list);
    await ref.read(notificationBridgeProvider).setAllowedPackages(list);
  }

  Future<void> setMirroringEnabled(bool enabled) async {
    await ref.read(settingsProvider.notifier).setMirroringEnabled(enabled);
    await ref.read(notificationBridgeProvider).setMirroringEnabled(enabled);
  }

  Future<void> openNotificationAccessSettings() async {
    await ref.read(notificationBridgeProvider).openNotificationAccessSettings();
  }

  Future<void> sendTestWhatsAppNotification() async {
    await ref.read(notificationBridgeProvider).emitSimulatedNotification();
  }

  void dismissActiveBanner() {
    _bannerTimer?.cancel();
    if (_bannerQueue.isNotEmpty) {
      final next = _bannerQueue.removeFirst();
      _showBanner(next);
    } else {
      state = state.copyWith(clearActiveBanner: true);
    }
  }

  void markAllRead() {
    state = state.copyWith(unreadCount: 0);
  }

  Future<void> clearHistory() async {
    _bannerQueue.clear();
    _bannerTimer?.cancel();
    await ref.read(notificationDaoProvider).clearAll();
    state = state.copyWith(
      history: const <NotificationData>[],
      unreadCount: 0,
      clearActiveBanner: true,
    );
  }

  void _onNativeEvent(Map<String, dynamic> event) {
    if (ref.read(roleProvider).role != DeviceRole.primary) return;
    if (!ref.read(settingsProvider).mirroringEnabled) return;
    if (!ref.read(bleConnectionProvider).isAuthenticated) return;

    final eventType = event['event'] as String?;
    if (eventType == 'notificationPosted' ||
        eventType == 'notificationUpdated') {
      final data = NotificationData.fromMap(event);
      final msgType = eventType == 'notificationUpdated'
          ? MessageType.notificationUpdated
          : MessageType.notificationReceived;
      ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
            type: msgType,
            payload: data.toProtocolPayload(),
            ackRequired: msgType == MessageType.notificationReceived,
          );
    } else if (eventType == 'notificationRemoved') {
      final key = event['notificationKey'] as String?;
      if (key != null && key.isNotEmpty) {
        ref.read(bleConnectionProvider.notifier).sendProtocolMessage(
              type: MessageType.notificationDismissed,
              payload: <String, dynamic>{'notificationKey': key},
              ackRequired: false,
            );
      }
    }
  }

  void _onBleMessage(CommunicationMessage msg) {
    if (ref.read(roleProvider).role != DeviceRole.secondary) return;

    switch (msg.type) {
      case MessageType.notificationReceived:
      case MessageType.notificationUpdated:
        _handleIncomingSecondaryNotification(
          NotificationData.fromMap(msg.payload),
          isUpdate: msg.type == MessageType.notificationUpdated,
        );
        break;
      case MessageType.notificationDismissed:
        final key = msg.payload['notificationKey'] as String?;
        if (key != null) {
          _handleRemoteDismissed(key);
        }
        break;
      default:
        break;
    }
  }

  Future<void> _handleIncomingSecondaryNotification(
    NotificationData raw, {
    required bool isUpdate,
  }) async {
    await ref.read(notificationDaoProvider).upsert(raw);
    final history = await ref.read(notificationDaoProvider).getHistory();

    final hideBody = ref.read(settingsProvider).hideNotificationBodyWhileRiding;
    final displayData = hideBody
        ? raw.copyWith(body: 'New message (hidden by riding privacy)')
        : raw;

    state = state.copyWith(
      history: history,
      unreadCount: isUpdate ? state.unreadCount : state.unreadCount + 1,
    );

    if (state.activeBanner == null ||
        (isUpdate &&
            state.activeBanner?.notificationKey == displayData.notificationKey)) {
      _showBanner(displayData);
    } else if (_bannerQueue.length < 3) {
      _bannerQueue.addLast(displayData);
    }
  }

  Future<void> _handleRemoteDismissed(String key) async {
    await ref.read(notificationDaoProvider).markDismissed(key);
    final history = await ref.read(notificationDaoProvider).getHistory();
    state = state.copyWith(history: history);
    if (state.activeBanner?.notificationKey == key) {
      dismissActiveBanner();
    }
  }

  void _showBanner(NotificationData data) {
    _bannerTimer?.cancel();
    final durationSec =
        ref.read(settingsProvider).notificationBannerSeconds.clamp(3, 12);
    state = state.copyWith(activeBanner: data);
    _bannerTimer = Timer(Duration(seconds: durationSec), dismissActiveBanner);
  }
}

final notificationProvider =
    NotifierProvider<NotificationNotifier, NotificationState>(
  NotificationNotifier.new,
);
