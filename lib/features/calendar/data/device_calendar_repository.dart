import 'package:add_2_calendar/add_2_calendar.dart';

import '../domain/entities/calendar_entry.dart';
import '../domain/repositories/calendar_repository.dart';

/// Agenda con la app de calendario del celular (modo invitado, E9).
///
/// Abre el formulario «Nuevo evento» ya completado; el usuario lo guarda. No
/// necesita cuenta ni permisos (`android.intent.action.INSERT`).
class DeviceCalendarRepository implements CalendarRepository {
  const DeviceCalendarRepository({
    Future<bool> Function(Event event) openNewEventForm =
        Add2Calendar.addEvent2Cal,
  }) : _openNewEventForm = openNewEventForm;

  final Future<bool> Function(Event event) _openNewEventForm;

  @override
  CalendarDestination get destination => CalendarDestination.deviceCalendar;

  static Event toDeviceEvent(CalendarEntry entry) => Event(
        title: entry.title,
        description: entry.description,
        location: entry.location,
        startDate: entry.startsAt,
        endDate: entry.endsAt,
        timeZone: 'America/Lima',
        iosParams: const IOSParams(reminder: Duration(hours: 1)),
      );

  @override
  Future<ScheduledVisit> addEntry(CalendarEntry entry) async {
    final bool isOpened = await _openNewEventForm(toDeviceEvent(entry));
    if (!isOpened) {
      throw const CalendarUnavailableException(
        'No se encontró una app de calendario en este celular.',
      );
    }
    return ScheduledVisit(
      placeId: entry.placeId,
      startsAt: entry.startsAt,
      destination: destination,
    );
  }
}
