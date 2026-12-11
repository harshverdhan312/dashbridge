import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_connect/presentation/shared/role_selection_screen.dart';

void main() {
  testWidgets('RoleSelectionScreen displays Primary and Secondary role options',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: RoleSelectionScreen(),
        ),
      ),
    );

    expect(find.text('DASHBRIDGE'), findsOneWidget);
    expect(find.text('Primary Device — Controller'), findsOneWidget);
    expect(find.text('Secondary Device — Vehicle Display'), findsOneWidget);
  });
}
