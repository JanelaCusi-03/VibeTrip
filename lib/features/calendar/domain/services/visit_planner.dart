import '../../../../core/domain/context_types.dart';
import '../../../places/domain/entities/place.dart';
import '../entities/calendar_entry.dart';

/// Arma la visita a un lugar con un horario sugerido (E9).
///
/// El horario sale de las mejores franjas del lugar (`best_time_buckets`):
/// un mirador al atardecer, un bar de noche. Se propone la **próxima**
/// franja con al menos [minimumLeadTime] de anticipación; el usuario puede
/// cambiarla antes de confirmar.
class VisitPlanner {
  const VisitPlanner({this.minimumLeadTime = const Duration(hours: 1)});

  final Duration minimumLeadTime;

  /// Hora de inicio sugerida para cada franja (hora local de Cusco).
  static const Map<TimeBucket, (int hour, int minute)> bucketStartTimes =
      <TimeBucket, (int, int)>{
    TimeBucket.morning: (9, 0),
    TimeBucket.afternoon: (15, 0),
    TimeBucket.evening: (17, 30),
    TimeBucket.night: (20, 30),
  };

  /// Duración típica de la visita según la categoría.
  static Duration durationFor(String categorySlug) => switch (categorySlug) {
        'museo' || 'sitio_historico' => const Duration(hours: 2),
        'bar' || 'discoteca' => const Duration(hours: 2, minutes: 30),
        'restaurante' => const Duration(hours: 1, minutes: 30),
        'mirador' || 'cafeteria' || 'artesania' => const Duration(hours: 1),
        'aventura' => const Duration(hours: 4),
        _ => const Duration(hours: 1, minutes: 30),
      };

  /// Próximo inicio de una de las franjas del lugar a partir de [now].
  DateTime suggestStart(Place place, DateTime now) {
    final Iterable<TimeBucket> buckets = place.bestTimeBuckets.isEmpty
        ? const <TimeBucket>[TimeBucket.afternoon]
        : place.bestTimeBuckets;
    final DateTime earliest = now.add(minimumLeadTime);
    DateTime? best;
    for (int dayOffset = 0; dayOffset <= 1; dayOffset++) {
      for (final TimeBucket bucket in buckets) {
        final (int hour, int minute) = bucketStartTimes[bucket]!;
        final DateTime candidate =
            DateTime(now.year, now.month, now.day + dayOffset, hour, minute);
        if (!candidate.isBefore(earliest) &&
            (best == null || candidate.isBefore(best))) {
          best = candidate;
        }
      }
      if (best != null) return best;
    }
    // Inalcanzable: al día siguiente siempre hay una franja futura.
    return earliest;
  }

  CalendarEntry plan(
    Place place, {
    required DateTime now,
    DateTime? startsAt,
    String? recommendationReason,
  }) {
    final DateTime start = startsAt ?? suggestStart(place, now);
    final String coordinates =
        '${place.location.latitude},${place.location.longitude}';
    return CalendarEntry(
      placeId: place.id,
      title: 'Visita: ${place.name}',
      description: <String>[
        if (place.description.isNotEmpty) place.description,
        if (recommendationReason != null) recommendationReason,
        'Cómo llegar: https://www.google.com/maps/search/?api=1&query=$coordinates',
        'Agendado con VibeTrip',
      ].join('\n\n'),
      startsAt: start,
      endsAt: start.add(durationFor(place.category.slug)),
      location: place.address ?? coordinates,
    );
  }
}
