import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/enums/dashboard_mode.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/settings_provider.dart';

class RoleSelectionScreen extends ConsumerStatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  ConsumerState<RoleSelectionScreen> createState() =>
      _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends ConsumerState<RoleSelectionScreen> {
  final TextEditingController _nameController = TextEditingController();
  DashboardMode _secondaryMode = DashboardMode.motorcycle;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickRole(DeviceRole role) async {
    final fallback =
        role == DeviceRole.primary ? 'Primary Phone' : 'Vehicle Display';
    final entered = _nameController.text.trim();
    if (role == DeviceRole.secondary) {
      await ref.read(settingsProvider.notifier).setDashboardMode(_secondaryMode);
    }
    await ref.read(roleProvider.notifier).selectRole(
          role,
          deviceName: entered.isEmpty ? fallback : entered,
        );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 12),
            const Text(
              'DASHBRIDGE',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Dual-Device Vehicle Infotainment\nSelect this Android device\'s role to continue.',
              style: TextStyle(
                fontSize: 15,
                color: Color(0xFFB0BEC5),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _nameController,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Device Display Name (optional)',
                hintText: 'e.g., Pocket Pixel or Handlebar Display',
                filled: true,
                fillColor: const Color(0xFF12161F),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 20),
            _RoleCard(
              icon: Icons.smartphone,
              title: 'Primary Device — Controller',
              subtitle:
                  'Pocket smartphone. Handles destination search, notification mirroring, call control, HFP headset audio, and Wi-Fi hotspot.',
              accentColor: const Color(0xFF00E676),
              onTap: () => _pickRole(DeviceRole.primary),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF0C1017),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF40C4FF).withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RoleCard(
                    icon: Icons.two_wheeler,
                    title: 'Secondary Device — Vehicle Display',
                    subtitle:
                        'Mounted cockpit phone. Renders turn-by-turn navigation, incoming call controls, and mirrored alerts.',
                    accentColor: const Color(0xFF40C4FF),
                    bordered: false,
                    onTap: () => _pickRole(DeviceRole.secondary),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<DashboardMode>(
                    segments: const [
                      ButtonSegment<DashboardMode>(
                        value: DashboardMode.motorcycle,
                        icon: Icon(Icons.two_wheeler),
                        label: Text('Motorcycle Mode'),
                      ),
                      ButtonSegment<DashboardMode>(
                        value: DashboardMode.car,
                        icon: Icon(Icons.directions_car),
                        label: Text('Car Mode'),
                      ),
                    ],
                    selected: <DashboardMode>{_secondaryMode},
                    onSelectionChanged: (sel) {
                      setState(() => _secondaryMode = sel.first);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
    this.bordered = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;
  final bool bordered;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: EdgeInsets.all(bordered ? 20 : 8),
        decoration: bordered
            ? BoxDecoration(
                color: const Color(0xFF12161F),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.45),
                  width: 1.5,
                ),
              )
            : null,
        child: Row(
          children: [
            Icon(icon, size: 40, color: accentColor),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFFB0BEC5),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: accentColor),
          ],
        ),
      ),
    );
  }
}
