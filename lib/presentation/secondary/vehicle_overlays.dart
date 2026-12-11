import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/data/models/call_models.dart';
import 'package:smart_connect/data/models/notification_data.dart';
import 'package:smart_connect/state/call_provider.dart';
import 'package:smart_connect/state/notification_provider.dart';

class VehicleGlobalOverlays extends ConsumerWidget {
  const VehicleGlobalOverlays({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final callSession = ref.watch(callProvider.select((s) => s.activeSession));
    final activeBanner =
        ref.watch(notificationProvider.select((s) => s.activeBanner));

    return Stack(
      children: [
        if (activeBanner != null &&
            (callSession == null || callSession.state != CallState.ringing))
          Positioned(
            left: 12,
            right: 12,
            top: MediaQuery.of(context).padding.top + 8,
            child: NotificationBannerOverlay(
              notification: activeBanner,
              onDismiss: () =>
                  ref.read(notificationProvider.notifier).dismissActiveBanner(),
            ),
          ),
        if (callSession != null &&
            (callSession.state == CallState.active ||
                callSession.state == CallState.connecting))
          Positioned(
            left: 12,
            right: 12,
            top: MediaQuery.of(context).padding.top + 8,
            child: ActiveCallBanner(
              session: callSession,
              onEnd: () =>
                  ref.read(callProvider.notifier).declineOrEndFromSecondary(),
            ),
          ),
        if (callSession != null && callSession.state == CallState.ringing)
          Positioned.fill(
            child: IncomingCallOverlay(
              session: callSession,
              onAccept: () =>
                  ref.read(callProvider.notifier).acceptFromSecondary(),
              onDecline: () =>
                  ref.read(callProvider.notifier).declineOrEndFromSecondary(),
            ),
          ),
      ],
    );
  }
}

class IncomingCallOverlay extends StatelessWidget {
  const IncomingCallOverlay({
    super.key,
    required this.session,
    required this.onAccept,
    required this.onDecline,
  });

  final CallSession session;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xF505070B),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                children: [
                  const SizedBox(height: 24),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00E676).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF00E676)),
                    ),
                    child: const Text(
                      'INCOMING CALL ON PRIMARY',
                      style: TextStyle(
                        color: Color(0xFF00E676),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  const CircleAvatar(
                    radius: 48,
                    backgroundColor: Color(0xFF1A2230),
                    child: Icon(
                      Icons.person,
                      size: 52,
                      color: Color(0xFF40C4FF),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    session.displayTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (session.phoneNumber != null &&
                      session.phoneNumber != session.displayTitle) ...[
                    const SizedBox(height: 8),
                    Text(
                      session.phoneNumber!,
                      style: const TextStyle(
                        color: Color(0xFFB0BEC5),
                        fontSize: 18,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                  if (session.statusMessage != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      session.statusMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFFFAB00),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              Column(
                children: [
                  const Text(
                    'Audio routes to Bluetooth Headset (HFP) on Primary',
                    style: TextStyle(color: Color(0xFF78909C), fontSize: 12),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 72,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFFF5252),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            onPressed: onDecline,
                            icon: const Icon(Icons.call_end, size: 30),
                            label: const Text(
                              'DECLINE',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: SizedBox(
                          height: 72,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF00E676),
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            onPressed: onAccept,
                            icon: const Icon(Icons.call, size: 30),
                            label: const Text(
                              'ACCEPT',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ActiveCallBanner extends StatefulWidget {
  const ActiveCallBanner({
    super.key,
    required this.session,
    required this.onEnd,
  });

  final CallSession session;
  final VoidCallback onEnd;

  @override
  State<ActiveCallBanner> createState() => _ActiveCallBannerState();
}

class _ActiveCallBannerState extends State<ActiveCallBanner> {
  Timer? _ticker;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _syncElapsed();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(_syncElapsed);
      }
    });
  }

  void _syncElapsed() {
    final started = widget.session.startedAtMs;
    if (started == null) {
      _elapsedSeconds = 0;
    } else {
      _elapsedSeconds =
          ((DateTime.now().millisecondsSinceEpoch - started) ~/ 1000)
              .clamp(0, 86400);
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mins = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    final isConnecting = widget.session.state == CallState.connecting;

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xF010261D),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF00E676), width: 1.5),
        ),
        child: Row(
          children: [
            const Icon(Icons.headset_mic, color: Color(0xFF00E676), size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.session.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    isConnecting
                        ? 'Connecting call...'
                        : 'Active Call  •  $mins:$secs  •  HFP Audio',
                    style: const TextStyle(
                      color: Color(0xFF00E676),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF5252),
                foregroundColor: Colors.white,
                minimumSize: const Size(88, 44),
              ),
              onPressed: widget.onEnd,
              icon: const Icon(Icons.call_end, size: 18),
              label: const Text('END'),
            ),
          ],
        ),
      ),
    );
  }
}

class NotificationBannerOverlay extends StatelessWidget {
  const NotificationBannerOverlay({
    super.key,
    required this.notification,
    required this.onDismiss,
  });

  final NotificationData notification;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Dismissible(
        key: ValueKey<String>(notification.notificationKey),
        direction: DismissDirection.up,
        onDismissed: (_) => onDismiss(),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xF5121824),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF40C4FF), width: 1.5),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFF40C4FF).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.notifications_active,
                  color: Color(0xFF40C4FF),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          notification.appName.toUpperCase(),
                          style: const TextStyle(
                            color: Color(0xFF40C4FF),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        if (notification.isRedacted)
                          const Icon(
                            Icons.lock,
                            size: 14,
                            color: Color(0xFFFFAB00),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      notification.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (notification.body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        notification.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFE0E6ED),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, color: Color(0xFF78909C)),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
