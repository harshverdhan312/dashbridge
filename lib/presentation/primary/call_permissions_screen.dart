import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/state/call_provider.dart';

class CallPermissionsScreen extends ConsumerWidget {
  const CallPermissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final callState = ref.watch(callProvider);
    final perms = callState.permissions;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text('Call Control & OEM Compatibility'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () =>
                ref.read(callProvider.notifier).refreshPermissionsAndStart(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _PermRow(label: 'READ_PHONE_STATE (Call lifecycle)', granted: perms.readPhoneState),
          _PermRow(label: 'READ_CALL_LOG (Incoming caller number)', granted: perms.readCallLog),
          _PermRow(label: 'ANSWER_PHONE_CALLS (Tier 1 Accept/End)', granted: perms.answerPhoneCalls),
          _PermRow(label: 'READ_CONTACTS (Contact name lookup)', granted: perms.readContacts),
          _PermRow(label: 'ROLE_DIALER (Tier 2 InCallService)', granted: perms.isDefaultDialer),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: () =>
                  ref.read(callProvider.notifier).requestPermissions(),
              icon: const Icon(Icons.security),
              label: const Text('Grant Required Call Permissions'),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF12161F),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ANDROID OEM COMPATIBILITY (TIER 1 vs TIER 2)',
                  style: TextStyle(
                    color: Color(0xFF40C4FF),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'By default, Smart Connect uses Tier 1 (TelecomManager) so you keep your normal Phone app. '
                  'If your phone OEM blocks answering calls from a non-default dialer, enable Tier 2 (InCallService) below.',
                  style: TextStyle(color: Color(0xFFB0BEC5), fontSize: 13),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(callProvider.notifier).requestDefaultDialerRole(),
                  icon: const Icon(Icons.phone_in_talk),
                  label: Text(
                    perms.isDefaultDialer
                        ? 'Default Dialer Role Active'
                        : 'Set Smart Connect as Default Dialer (Tier 2)',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () =>
                ref.read(callProvider.notifier).simulateIncomingCall(),
            icon: const Icon(Icons.ring_volume),
            label: const Text('Simulate Incoming Call to Secondary'),
          ),
          if (callState.lastDiagnosticMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              'Last Call Execution: ${callState.lastDiagnosticMessage}',
              style: const TextStyle(
                color: Color(0xFF00E676),
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PermRow extends StatelessWidget {
  const _PermRow({required this.label, required this.granted});

  final String label;
  final bool granted;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        granted ? Icons.check_circle : Icons.cancel_outlined,
        color: granted ? const Color(0xFF00E676) : const Color(0xFFFFAB00),
      ),
      title: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
    );
  }
}
