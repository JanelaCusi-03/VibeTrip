import '../entities/calendar_entry.dart';
import '../repositories/calendar_repository.dart';

/// Caso de uso «Agendar visita» (HU-08, RF-19).
///
/// 1. Si la misma visita (lugar y hora) ya se agendó, lanza
///    [DuplicateVisitException] sin tocar el calendario (idempotencia, igual
///    que el `event_id` de la telemetría).
/// 2. La envía al calendario elegido (Strategy: Google Calendar o celular).
/// 3. La registra para detectar duplicados y mostrar «Agendado ✓».
class ScheduleVisitService {
  const ScheduleVisitService({
    required CalendarRepository calendarRepository,
    required ScheduledVisitStore visitStore,
  })  : _calendarRepository = calendarRepository,
        _visitStore = visitStore;

  final CalendarRepository _calendarRepository;
  final ScheduledVisitStore _visitStore;

  CalendarDestination get destination => _calendarRepository.destination;

  Future<ScheduledVisit> schedule(CalendarEntry entry) async {
    if (_visitStore.contains(entry.deduplicationKey)) {
      throw DuplicateVisitException(
        _visitStore.nextVisitTo(entry.placeId, now: entry.startsAt),
      );
    }
    final ScheduledVisit visit = await _calendarRepository.addEntry(entry);
    await _visitStore.save(visit, deduplicationKey: entry.deduplicationKey);
    return visit;
  }
}
