// Prueba de integración de extremo a extremo (Entregable 6, backlog #35).
//
// Corre en un dispositivo o emulador real con los datos semilla reales
// (18 curados + lugares de OpenStreetMap). Solo se fija el contexto (GPS,
// clima y hora) para que el resultado sea reproducible.
//
//   flutter test integration_test
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibetrip/app.dart';
import 'package:vibetrip/core/providers/core_providers.dart';
import 'package:vibetrip/core/providers/dependency_providers.dart';

import '../test/helpers/app_harness.dart' show FakeContextSensor;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> launchApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          // Plaza de Armas con cielo despejado: sin permisos de GPS ni red.
          contextSensorProvider.overrideWithValue(FakeContextSensor()),
          clockProvider.overrideWithValue(() => DateTime(2026, 11, 28, 19)),
        ],
        child: const VibeTripApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('onboarding completo → feed con lugares reales → mapa → detalle',
      (tester) async {
    await launchApp(tester);

    // HU-01: vibes, 12 cartas, 3 dilemas y ajustes.
    expect(find.text('¿Qué vibe buscas en tu viaje?'), findsOneWidget);
    await tapAndSettle(tester, find.textContaining('Cultura'));
    await tapAndSettle(tester, find.text('Siguiente'));

    for (int cardNumber = 1; cardNumber <= 12; cardNumber++) {
      expect(find.textContaining('($cardNumber/12)'), findsOneWidget);
      await tapAndSettle(tester, find.byTooltip('Me gusta'));
    }
    for (int dilemma = 0; dilemma < 3; dilemma++) {
      await tapAndSettle(tester, find.byType(InkWell).first);
    }
    expect(find.text('Último paso'), findsOneWidget);
    await tapAndSettle(tester, find.text('Ver mis recomendaciones'));

    // HU-02: feed con % de match sobre el seed real de Cusco.
    expect(find.text('¿Qué plan buscas hoy?'), findsOneWidget);
    expect(find.textContaining('% match'), findsWidgets);

    // RF-13: mapa con pines o burbujas (las teselas no se esperan: dependen
    // de la red, por eso no se usa pumpAndSettle aquí).
    await tester.tap(find.byTooltip('Ver mapa'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(MarkerLayer), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // RF-10: detalle del primer lugar recomendado.
    await tapAndSettle(tester, find.textContaining('% match').first);
    expect(find.text('¿Por qué este puntaje?'), findsOneWidget);
    // En pantallas pequeñas los botones están debajo del pliegue y la lista
    // aún no los construye: se desplaza hasta verlos.
    await tester.scrollUntilVisible(
      find.text('No me interesa'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Cómo llegar'), findsOneWidget);
    expect(find.text('No me interesa'), findsOneWidget);
  });
}
