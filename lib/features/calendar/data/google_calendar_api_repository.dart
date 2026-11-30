import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/data/json_reading.dart';
import '../domain/entities/calendar_entry.dart';
import '../domain/repositories/calendar_repository.dart';

/// Agenda en el Google Calendar de la cuenta con la API REST v3 (E9).
///
/// `POST https://www.googleapis.com/calendar/v3/calendars/primary/events`
/// con un token OAuth del scope [calendarEventsScope]. Se usa `http`, que ya
/// es dependencia del proyecto, en lugar del paquete `googleapis` completo.
class GoogleCalendarApiRepository implements CalendarRepository {
  GoogleCalendarApiRepository({
    required http.Client httpClient,
    required Future<String> Function() obtainAccessToken,
    this.timeZone = 'America/Lima',
  })  : _httpClient = httpClient,
        _obtainAccessToken = obtainAccessToken;

  /// Permiso mínimo: crear y editar eventos, sin leer el resto del calendario.
  static const String calendarEventsScope =
      'https://www.googleapis.com/auth/calendar.events';

  static final Uri eventsEndpoint = Uri.https(
    'www.googleapis.com',
    '/calendar/v3/calendars/primary/events',
  );

  final http.Client _httpClient;
  final Future<String> Function() _obtainAccessToken;

  /// Zona horaria de Cusco (UTC−5, sin horario de verano).
  final String timeZone;

  @override
  CalendarDestination get destination => CalendarDestination.googleCalendar;

  /// Cuerpo del evento según la API de Google Calendar v3.
  JsonMap toEventJson(CalendarEntry entry) => <String, Object?>{
        'summary': entry.title,
        'description': entry.description,
        if (entry.location != null) 'location': entry.location,
        'start': <String, Object?>{
          'dateTime': _localIso(entry.startsAt),
          'timeZone': timeZone,
        },
        'end': <String, Object?>{
          'dateTime': _localIso(entry.endsAt),
          'timeZone': timeZone,
        },
        'reminders': <String, Object?>{
          'useDefault': false,
          'overrides': <Object?>[
            <String, Object?>{'method': 'popup', 'minutes': 60},
          ],
        },
        'source': <String, Object?>{
          'title': 'VibeTrip',
          'url': 'https://github.com/JanelaCusi-03/VibeTrip',
        },
      };

  @override
  Future<ScheduledVisit> addEntry(CalendarEntry entry) async {
    final String accessToken = await _obtainAccessToken();
    final http.Response response;
    try {
      response = await _httpClient.post(
        eventsEndpoint,
        headers: <String, String>{
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(toEventJson(entry)),
      );
    } on http.ClientException catch (error) {
      throw CalendarUnavailableException(
        'No hay conexión con Google Calendar.',
        cause: error,
      );
    }

    switch (response.statusCode) {
      case 200 || 201:
        final JsonMap event =
            jsonDecode(utf8.decode(response.bodyBytes)) as JsonMap;
        return ScheduledVisit(
          placeId: entry.placeId,
          startsAt: entry.startsAt,
          destination: destination,
          externalEventId: event.readOptional<String>('id'),
        );
      case 401 || 403:
        throw const CalendarPermissionDeniedException();
      default:
        throw CalendarUnavailableException(
          'Google Calendar respondió ${response.statusCode}.',
          cause: response.body,
        );
    }
  }

  /// `2026-12-06T17:30:00`: hora local sin desfase; la zona va en `timeZone`.
  static String _localIso(DateTime dateTime) {
    String two(int value) => value.toString().padLeft(2, '0');
    final DateTime local = dateTime.isUtc ? dateTime.toLocal() : dateTime;
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
        '${two(local.day)}T${two(local.hour)}:${two(local.minute)}:00';
  }
}
