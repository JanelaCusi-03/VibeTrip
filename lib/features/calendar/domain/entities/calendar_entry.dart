/// Visita a un lugar lista para agendarse en un calendario (RF-19).
class CalendarEntry {
  CalendarEntry({
    required this.placeId,
    required this.title,
    required this.description,
    required this.startsAt,
    required this.endsAt,
    this.location,
  }) {
    if (!endsAt.isAfter(startsAt)) {
      throw ArgumentError.value(
        endsAt,
        'endsAt',
        'Debe ser posterior al inicio',
      );
    }
  }

  final String placeId;
  final String title;
  final String description;
  final DateTime startsAt;
  final DateTime endsAt;

  /// Dirección o coordenadas «lat,lon» (Google Calendar las abre en Maps).
  final String? location;

  Duration get duration => endsAt.difference(startsAt);

  /// Clave de idempotencia: el mismo lugar a la misma hora es la misma visita.
  String get deduplicationKey =>
      '$placeId@${startsAt.toUtc().toIso8601String()}';

  /// Copia con otro horario, conservando la duración.
  CalendarEntry rescheduledTo(DateTime newStart) => CalendarEntry(
        placeId: placeId,
        title: title,
        description: description,
        startsAt: newStart,
        endsAt: newStart.add(duration),
        location: location,
      );
}

/// Resultado de agendar: dónde quedó la visita.
class ScheduledVisit {
  const ScheduledVisit({
    required this.placeId,
    required this.startsAt,
    required this.destination,
    this.externalEventId,
  });

  final String placeId;
  final DateTime startsAt;
  final CalendarDestination destination;

  /// Id del evento en Google Calendar (solo con la API).
  final String? externalEventId;
}

/// A dónde se envió la visita.
enum CalendarDestination {
  /// Google Calendar de la cuenta, con la API y permiso `calendar.events`.
  googleCalendar('google_calendar', 'Google Calendar'),

  /// App de calendario del celular, sin permisos (modo invitado).
  deviceCalendar('device_calendar', 'tu calendario');

  const CalendarDestination(this.wireName, this.label);

  final String wireName;
  final String label;

  static CalendarDestination fromWireName(String wireName) => values.firstWhere(
        (destination) => destination.wireName == wireName,
        orElse: () => deviceCalendar,
      );
}
