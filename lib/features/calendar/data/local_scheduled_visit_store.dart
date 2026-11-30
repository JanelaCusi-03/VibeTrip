import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/data/json_reading.dart';
import '../domain/entities/calendar_entry.dart';
import '../domain/repositories/calendar_repository.dart';

/// Visitas agendadas en este celular (para «Agendado ✓» y no duplicar).
class LocalScheduledVisitStore implements ScheduledVisitStore {
  LocalScheduledVisitStore(this._preferences) {
    _visitsByKey = _read();
  }

  static const String storageKey = 'calendar.scheduled_visits.v1';

  final SharedPreferences _preferences;
  late Map<String, ScheduledVisit> _visitsByKey;

  @override
  bool contains(String deduplicationKey) =>
      _visitsByKey.containsKey(deduplicationKey);

  @override
  ScheduledVisit? nextVisitTo(String placeId, {required DateTime now}) {
    ScheduledVisit? next;
    for (final ScheduledVisit visit in _visitsByKey.values) {
      if (visit.placeId != placeId || visit.startsAt.isBefore(now)) continue;
      if (next == null || visit.startsAt.isBefore(next.startsAt)) next = visit;
    }
    return next;
  }

  @override
  Future<void> save(
    ScheduledVisit visit, {
    required String deduplicationKey,
  }) async {
    _visitsByKey[deduplicationKey] = visit;
    await _preferences.setString(
      storageKey,
      jsonEncode(<String, Object?>{
        for (final MapEntry<String, ScheduledVisit> entry
            in _visitsByKey.entries)
          entry.key: <String, Object?>{
            'place_id': entry.value.placeId,
            'starts_at': entry.value.startsAt.toUtc().toIso8601String(),
            'destination': entry.value.destination.wireName,
            'external_event_id': entry.value.externalEventId,
          },
      }),
    );
  }

  Map<String, ScheduledVisit> _read() {
    final String? encoded = _preferences.getString(storageKey);
    if (encoded == null) return <String, ScheduledVisit>{};
    try {
      final JsonMap document = jsonDecode(encoded) as JsonMap;
      return <String, ScheduledVisit>{
        for (final MapEntry<String, Object?> entry in document.entries)
          entry.key: _visitFromJson(entry.value! as JsonMap),
      };
    } on FormatException {
      return <String, ScheduledVisit>{};
    }
  }

  static ScheduledVisit _visitFromJson(JsonMap json) => ScheduledVisit(
        placeId: json.read<String>('place_id'),
        startsAt: DateTime.parse(json.read<String>('starts_at')).toLocal(),
        destination: CalendarDestination.fromWireName(
          json.read<String>('destination'),
        ),
        externalEventId: json.readOptional<String>('external_event_id'),
      );
}
