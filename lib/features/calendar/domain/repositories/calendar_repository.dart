import '../entities/calendar_entry.dart';

/// Destino donde se agenda una visita (Strategy: Google Calendar o la app de
/// calendario del celular).
abstract interface class CalendarRepository {
  CalendarDestination get destination;

  /// Lanza [CalendarPermissionDeniedException] si el usuario no da permiso y
  /// [CalendarUnavailableException] ante cualquier otro problema.
  Future<ScheduledVisit> addEntry(CalendarEntry entry);
}

/// Registro local de visitas ya agendadas, para no duplicarlas.
abstract interface class ScheduledVisitStore {
  bool contains(String deduplicationKey);

  /// Próxima visita agendada a [placeId] a partir de [now]; `null` si no hay.
  ScheduledVisit? nextVisitTo(String placeId, {required DateTime now});

  Future<void> save(ScheduledVisit visit, {required String deduplicationKey});
}

class CalendarPermissionDeniedException implements Exception {
  const CalendarPermissionDeniedException();

  @override
  String toString() => 'CalendarPermissionDeniedException';
}

class CalendarUnavailableException implements Exception {
  const CalendarUnavailableException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => 'CalendarUnavailableException: $message ($cause)';
}

/// La misma visita (lugar y hora) ya estaba agendada.
class DuplicateVisitException implements Exception {
  const DuplicateVisitException(this.visit);

  final ScheduledVisit? visit;

  @override
  String toString() => 'DuplicateVisitException';
}
