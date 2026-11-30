import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:vibetrip/features/calendar/presentation/calendar_providers.dart';
import 'package:vibetrip/features/profile/presentation/user_profile_controller.dart';

import '../../helpers/app_harness.dart';
import 'calendar_test.dart' show FakeCalendarRepository;

void main() {
  late FakeCalendarRepository calendar;

  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    calendar = FakeCalendarRepository();
  });

  testWidgets(
      'agendar desde el detalle: horario sugerido, confirmación, «Agendado ✓» '
      'y sin duplicados (HU-08)', (tester) async {
    await pumpVibeTrip(
      tester,
      extraOverrides: [calendarRepositoryProvider.overrideWithValue(calendar)],
    );
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    final int interactionsBefore = container
        .read(userProfileControllerProvider)
        .requireValue
        .interactionCount;

    await tester.tap(find.text('Mirador de prueba'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agendar visita'));
    await tester.pumpAndSettle();

    // Reloj fijo: sábado 24 oct 2026, 19:00. El mirador es «de atardecer»:
    // se sugiere el domingo a las 17:30.
    expect(find.text('Dom 25 oct'), findsOneWidget);
    expect(find.textContaining('17:30'), findsOneWidget);
    expect(find.textContaining('app de calendario'), findsOneWidget);

    await tester.tap(find.text('Agendar en tu calendario'));
    await tester.pumpAndSettle();

    expect(calendar.calls, 1);
    expect(
      find.textContaining('Visita agendada en tu calendario'),
      findsOneWidget,
    );
    expect(find.text('Agendado: Dom 25 oct · 17:30 ✓'), findsOneWidget);
    expect(
      container
          .read(userProfileControllerProvider)
          .requireValue
          .interactionCount,
      interactionsBefore + 1,
    );

    // Mismo lugar y misma hora: se avisa y no se vuelve a agendar.
    await tester.tap(find.text('Agendado: Dom 25 oct · 17:30 ✓'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agendar en tu calendario'));
    await tester.pumpAndSettle();
    expect(
      find.text('Ya tenías esta visita agendada para ese día y hora.'),
      findsOneWidget,
    );
    expect(calendar.calls, 1);
  });
}
