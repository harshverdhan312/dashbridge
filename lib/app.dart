import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_connect/core/enums/device_role.dart';
import 'package:smart_connect/presentation/primary/primary_home_screen.dart';
import 'package:smart_connect/presentation/secondary/full_navigation_screen.dart';
import 'package:smart_connect/presentation/secondary/secondary_dashboard_screen.dart';
import 'package:smart_connect/presentation/shared/role_selection_screen.dart';
import 'package:smart_connect/state/ble_providers.dart';
import 'package:smart_connect/state/call_provider.dart';
import 'package:smart_connect/state/device_status_provider.dart';
import 'package:smart_connect/state/navigation_provider.dart';
import 'package:smart_connect/state/notification_provider.dart';

class SmartConnectApp extends ConsumerWidget {
  const SmartConnectApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roleState = ref.watch(roleProvider);
    final navSession = ref.watch(navigationProvider.select((s) => s.session));

    // Keep core role-aware coordinators mounted while app is running.
    if (roleState.isLoaded && roleState.role != DeviceRole.unassigned) {
      ref.watch(notificationProvider);
      ref.watch(callProvider);
      ref.watch(deviceStatusProvider);
    }

    Widget homeScreen;
    if (!roleState.isLoaded) {
      homeScreen = const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    } else if (roleState.role == DeviceRole.unassigned) {
      homeScreen = const RoleSelectionScreen();
    } else if (roleState.role == DeviceRole.primary) {
      homeScreen = const PrimaryHomeScreen();
    } else if (navSession != null) {
      homeScreen = const FullNavigationScreen();
    } else {
      homeScreen = const SecondaryDashboardScreen();
    }

    return MaterialApp(
      title: 'DashBridge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF000000),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E676),
          secondary: Color(0xFF40C4FF),
          surface: Color(0xFF12161F),
          error: Color(0xFFFF5252),
        ),
      ),
      home: homeScreen,
    );
  }
}
