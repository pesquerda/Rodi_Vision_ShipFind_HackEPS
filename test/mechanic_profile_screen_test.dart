import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/screens/mechanic_profile_screen.dart';

void main() {
  testWidgets('shows mechanic activity stats and latest saved inspections', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MechanicProfileScreen(
          inspectionsThisMonth: 3,
          inspections: [
            MechanicInspectionSummary(
              plate: '1234 ABC',
              vehicle: 'Seat León',
              status: 'Atención',
              date: DateTime(2026, 11, 28),
              defectsCount: 2,
            ),
            MechanicInspectionSummary(
              plate: '5678 DEF',
              vehicle: 'Volkswagen Golf',
              status: 'Óptimo',
              date: DateTime(2026, 11, 27),
              defectsCount: 0,
            ),
          ],
        ),
      ),
    );

    expect(find.text('Cuenta de mecánico'), findsOneWidget);
    expect(find.text('Revisiones este mes'), findsOneWidget);
    expect(find.text('Total realizadas'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('1234 ABC'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1234 ABC'), findsOneWidget);
    expect(find.text('2 hallazgos'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Perfil local de este dispositivo'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Perfil local de este dispositivo'), findsOneWidget);
  });
}
