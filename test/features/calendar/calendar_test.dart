import 'dart:convert';

import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibetrip/core/domain/context_types.dart';
import 'package:vibetrip/features/calendar/data/device_calendar_repository.dart';
import 'package:vibetrip/features/calendar/data/google_calendar_api_repository.dart';
import 'package:vibetrip/features/calendar/data/local_scheduled_visit_store.dart';
import 'package:vibetrip/features/calendar/domain/entities/calendar_entry.dart';
import 'package:vibetrip/features/calendar/domain/repositories/calendar_repository.dart';
import 'package:vibetrip/features/calendar/domain/services/schedule_visit_service.dart';
import 'package:vibetrip/features/calendar/domain/services/visit_planner.dart';
import 'package:vibetrip/features/calendar/presentation/schedule_visit_sheet.dart';
import 'package:vibetrip/features/places/domain/entities/place.dart';
import 'package:vibetrip/features/telemetry/domain/entities/interaction_type.dart';

import '../../helpers/fixtures.dart';

CalendarEntry buildEntry({
  String placeId = 'mirador',
  DateTime? startsAt,
  Duration duration = const Duration(hours: 1),
}) {
  final DateTime start = startsAt ?? DateTime(2026, 12, 6, 17, 30);
  return CalendarEntry(
    placeId: placeId,
    title: 'Visita: Mirador',
    description: 'Descripción',
    startsAt: start,
    endsAt: start.add(duration),
    location: '-13.5,-71.9',
  );
}

class FakeCalendarRepository implements CalendarRepository {
  int calls = 0;

  @override
  CalendarDestination get destination => CalendarDestination.deviceCalendar;

  @override
  Future<ScheduledVisit> addEntry(CalendarEntry entry) async {
    calls++;
    return ScheduledVisit(
      placeId: entry.placeId,
      startsAt: entry.startsAt,
      destination: destination,
    );
  }
}

void main() {
  group('CalendarEntry', () {
    test('valida el horario, deduplica por lugar y hora y se reprograma', () {
      expect(
        () => buildEntry(duration: Duration.zero),
        throwsArgumentError,
      );
      final CalendarEntry entry = buildEntry();
      expect(entry.duration, const Duration(hours: 1));
      expect(entry.deduplicationKey, startsWith('mirador@'));
      expect(
        buildEntry().deduplicationKey,
        entry.deduplicationKey,
      );

      final CalendarEntry moved = entry.rescheduledTo(DateTime(2026, 12, 7, 9));
      expect(moved.startsAt, DateTime(2026, 12, 7, 9));
      expect(moved.duration, entry.duration);
      expect(moved.deduplicationKey, isNot(entry.deduplicationKey));
    });

    test('CalendarDestination por nombre, con respaldo al celular', () {
      expect(
        CalendarDestination.fromWireName('google_calendar'),
        CalendarDestination.googleCalendar,
      );
      expect(
        CalendarDestination.fromWireName('otro'),
        CalendarDestination.deviceCalendar,
      );
    });

    test('las excepciones describen la causa', () {
      expect(
        const CalendarPermissionDeniedException().toString(),
        contains('Permission'),
      );
      expect(
        const CalendarUnavailableException('Sin red', cause: 'x').toString(),
        contains('Sin red'),
      );
      expect(
        const DuplicateVisitException(null).toString(),
        contains('Duplicate'),
      );
    });
  });

  group('VisitPlanner', () {
    const VisitPlanner planner = VisitPlanner();
    final Place mirador = buildPlace(
      bestTimeBuckets: <TimeBucket>{TimeBucket.evening},
    );

    test('propone la próxima franja del lugar con 1 h de anticipación', () {
      expect(
        planner.suggestStart(mirador, DateTime(2026, 12, 6, 10)),
        DateTime(2026, 12, 6, 17, 30),
      );
      // A las 17:00 ya no llega con 1 h de anticipación: mañana.
      expect(
        planner.suggestStart(mirador, DateTime(2026, 12, 6, 17)),
        DateTime(2026, 12, 7, 17, 30),
      );
    });

    test('con varias franjas elige la más cercana; sin franjas, la tarde', () {
      final Place cafe = buildPlace(
        bestTimeBuckets: <TimeBucket>{TimeBucket.morning, TimeBucket.night},
      );
      expect(
        planner.suggestStart(cafe, DateTime(2026, 12, 6, 12)),
        DateTime(2026, 12, 6, 20, 30),
      );
      expect(
        planner.suggestStart(cafe, DateTime(2026, 12, 6, 22)),
        DateTime(2026, 12, 7, 9),
      );
      expect(
        planner.suggestStart(buildPlace(), DateTime(2026, 12, 6, 8)),
        DateTime(2026, 12, 6, 15),
      );
    });

    test('duración por categoría', () {
      expect(VisitPlanner.durationFor('museo'), const Duration(hours: 2));
      expect(
        VisitPlanner.durationFor('bar'),
        const Duration(hours: 2, minutes: 30),
      );
      expect(VisitPlanner.durationFor('mirador'), const Duration(hours: 1));
      expect(VisitPlanner.durationFor('aventura'), const Duration(hours: 4));
      expect(
        VisitPlanner.durationFor('restaurante'),
        const Duration(hours: 1, minutes: 30),
      );
      expect(
        VisitPlanner.durationFor('parque'),
        const Duration(hours: 1, minutes: 30),
      );
    });

    test('plan arma título, descripción con enlace y ubicación', () {
      final CalendarEntry entry = planner.plan(
        mirador,
        now: DateTime(2026, 12, 6, 10),
        recommendationReason: 'Te gusta lo tranquilo',
      );
      expect(entry.title, 'Visita: Lugar de prueba');
      expect(entry.description, contains('Te gusta lo tranquilo'));
      expect(entry.description, contains('google.com/maps'));
      expect(entry.description, contains('Agendado con VibeTrip'));
      expect(entry.location, '-13.5167,-71.9788');
      expect(entry.duration, const Duration(hours: 1));

      final CalendarEntry chosen = planner.plan(
        mirador,
        now: DateTime(2026, 12, 6, 10),
        startsAt: DateTime(2026, 12, 8, 6),
      );
      expect(chosen.startsAt, DateTime(2026, 12, 8, 6));
    });
  });

  group('ScheduleVisitService', () {
    late FakeCalendarRepository calendar;
    late LocalScheduledVisitStore store;
    late ScheduleVisitService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      calendar = FakeCalendarRepository();
      store = LocalScheduledVisitStore(await SharedPreferences.getInstance());
      service = ScheduleVisitService(
        calendarRepository: calendar,
        visitStore: store,
      );
    });

    test('agenda y registra; la misma visita no se duplica', () async {
      final CalendarEntry entry = buildEntry();
      final ScheduledVisit visit = await service.schedule(entry);

      expect(visit.placeId, 'mirador');
      expect(service.destination, CalendarDestination.deviceCalendar);
      expect(store.contains(entry.deduplicationKey), isTrue);

      await expectLater(
        service.schedule(buildEntry()),
        throwsA(
          isA<DuplicateVisitException>()
              .having((error) => error.visit?.placeId, 'visita', 'mirador'),
        ),
      );
      expect(calendar.calls, 1);

      // Otro horario sí se agenda.
      await service.schedule(entry.rescheduledTo(DateTime(2026, 12, 7, 9)));
      expect(calendar.calls, 2);
    });
  });

  group('LocalScheduledVisitStore', () {
    test('próxima visita futura del lugar y persistencia', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      final LocalScheduledVisitStore store =
          LocalScheduledVisitStore(preferences);
      final DateTime now = DateTime(2026, 12, 6, 12);

      for (final (String placeId, DateTime startsAt) in <(String, DateTime)>[
        ('mirador', DateTime(2026, 12, 5, 17, 30)), // pasada
        ('mirador', DateTime(2026, 12, 9, 17, 30)),
        ('mirador', DateTime(2026, 12, 7, 17, 30)),
        ('bar', DateTime(2026, 12, 6, 20, 30)),
      ]) {
        await store.save(
          ScheduledVisit(
            placeId: placeId,
            startsAt: startsAt,
            destination: CalendarDestination.googleCalendar,
            externalEventId: 'evento-$placeId',
          ),
          deduplicationKey: '$placeId@${startsAt.toIso8601String()}',
        );
      }

      expect(
        store.nextVisitTo('mirador', now: now)?.startsAt,
        DateTime(2026, 12, 7, 17, 30),
      );
      expect(store.nextVisitTo('museo', now: now), isNull);

      final LocalScheduledVisitStore reloaded =
          LocalScheduledVisitStore(preferences);
      final ScheduledVisit? bar = reloaded.nextVisitTo('bar', now: now);
      expect(bar?.destination, CalendarDestination.googleCalendar);
      expect(bar?.externalEventId, 'evento-bar');
    });

    test('un registro corrupto se trata como vacío', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LocalScheduledVisitStore.storageKey: '{no es json',
      });
      final LocalScheduledVisitStore store =
          LocalScheduledVisitStore(await SharedPreferences.getInstance());
      expect(store.contains('x'), isFalse);
    });
  });

  group('GoogleCalendarApiRepository', () {
    late List<http.Request> requests;

    GoogleCalendarApiRepository buildRepository(
      Future<http.Response> Function(http.Request request) handler,
    ) =>
        GoogleCalendarApiRepository(
          httpClient: MockClient((request) {
            requests.add(request);
            return handler(request);
          }),
          obtainAccessToken: () async => 'token-123',
        );

    setUp(() => requests = <http.Request>[]);

    test('crea el evento con token, zona horaria y recordatorio', () async {
      final GoogleCalendarApiRepository repository = buildRepository(
        (_) async =>
            http.Response(jsonEncode(<String, Object?>{'id': 'ev1'}), 200),
      );

      final ScheduledVisit visit = await repository.addEntry(buildEntry());

      expect(visit.externalEventId, 'ev1');
      expect(visit.destination, CalendarDestination.googleCalendar);
      final http.Request request = requests.single;
      expect(request.url, GoogleCalendarApiRepository.eventsEndpoint);
      expect(request.headers['Authorization'], 'Bearer token-123');
      final Map<String, Object?> body =
          jsonDecode(request.body) as Map<String, Object?>;
      expect(body['summary'], 'Visita: Mirador');
      expect(body['start'], <String, Object?>{
        'dateTime': '2026-12-06T17:30:00',
        'timeZone': 'America/Lima',
      });
      expect(
        (body['end']! as Map<String, Object?>)['dateTime'],
        '2026-12-06T18:30:00',
      );
      expect(jsonEncode(body['reminders']), contains('"minutes":60'));
    });

    test('401/403 es falta de permiso; 500 o sin red, no disponible', () async {
      await expectLater(
        buildRepository((_) async => http.Response('', 403))
            .addEntry(buildEntry()),
        throwsA(isA<CalendarPermissionDeniedException>()),
      );
      await expectLater(
        buildRepository((_) async => http.Response('error', 500))
            .addEntry(buildEntry()),
        throwsA(isA<CalendarUnavailableException>()),
      );
      await expectLater(
        buildRepository((_) async => throw http.ClientException('sin red'))
            .addEntry(buildEntry()),
        throwsA(isA<CalendarUnavailableException>()),
      );
    });
  });

  group('DeviceCalendarRepository', () {
    test('abre el formulario del calendario con los datos de la visita',
        () async {
      Event? opened;
      final DeviceCalendarRepository repository = DeviceCalendarRepository(
        openNewEventForm: (event) async {
          opened = event;
          return true;
        },
      );

      final ScheduledVisit visit = await repository.addEntry(buildEntry());

      expect(visit.destination, CalendarDestination.deviceCalendar);
      expect(opened?.title, 'Visita: Mirador');
      expect(opened?.startDate, DateTime(2026, 12, 6, 17, 30));
      expect(opened?.location, '-13.5,-71.9');
    });

    test('sin app de calendario lanza CalendarUnavailableException', () async {
      await expectLater(
        DeviceCalendarRepository(openNewEventForm: (_) async => false)
            .addEntry(buildEntry()),
        throwsA(isA<CalendarUnavailableException>()),
      );
    });
  });

  test('formatVisitDate en español sin intl', () {
    expect(formatVisitDate(DateTime(2026, 12, 6, 17, 30)), 'Dom 6 dic · 17:30');
    expect(formatVisitDate(DateTime(2026, 6, 1, 9, 5)), 'Lun 1 jun · 09:05');
  });

  test('agendar es una señal explícita fuerte (+0.90)', () {
    expect(InteractionType.calendarAdd.wireName, 'calendar_add');
    expect(InteractionType.calendarAdd.isImplicit, isFalse);
    expect(InteractionType.calendarAdd.baseSignalWeight, 0.90);
  });
}
