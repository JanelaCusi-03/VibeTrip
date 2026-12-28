import '../../places/domain/entities/search_area.dart';
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../../../core/domain/tag_vector.dart';
import '../../places/domain/entities/place_category.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/context_types.dart';
import '../../../core/domain/geo_distance.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../places/domain/entities/place.dart';
import '../../profile/domain/entities/user_profile.dart';
import '../../profile/presentation/user_profile_controller.dart';
import '../domain/entities/recommendation_context.dart';
import '../domain/entities/recommendation_result.dart';
import '../domain/services/recommendation_context_builder.dart';

/// Zona manual por defecto (E1 §1.4): Plaza de Armas del Cusco, donde están
/// los datos semilla.
const GeoPoint manualZoneLocation = GeoPoint(
  latitude: -13.5167,
  longitude: -71.9788,
);
const String manualZoneLabel = 'Centro de Cusco';

/// De dónde salió la ubicación del contexto actual.
enum LocationSourceKind { deviceGps, manualZone }

/// `true` para usar el GPS; `false` para fijar la zona manual.
final NotifierProvider<UseDeviceLocationNotifier, bool>
    useDeviceLocationProvider =
    NotifierProvider<UseDeviceLocationNotifier, bool>(
  UseDeviceLocationNotifier.new,
);

class UseDeviceLocationNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void toggle() => state = !state;
}

/// Filtro rápido seleccionado (o ninguno).
final NotifierProvider<QuickFilterNotifier, QuickFilter?> quickFilterProvider =
    NotifierProvider<QuickFilterNotifier, QuickFilter?>(
  QuickFilterNotifier.new,
);

class QuickFilterNotifier extends Notifier<QuickFilter?> {
  @override
  QuickFilter? build() => null;

  /// Tocar el filtro activo lo desactiva.
  void select(QuickFilter filter) => state = state == filter ? null : filter;
}

class FeedContext {
  const FeedContext({required this.context, required this.locationSource});

  final RecommendationContext context;
  final LocationSourceKind locationSource;

  SearchArea get searchArea => SearchArea(
        center: context.userLocation ?? manualZoneLocation,
        radiusInMeters: context.searchRadiusInMeters,
      );
}

/// Contexto actual: perfil + reloj + GPS (o zona manual) + clima + filtro.
///
/// Solo se recalcula si cambian los *defaults* del perfil, no con cada
/// interacción (evita pedir GPS y clima en cada evento de telemetría).
final FutureProvider<FeedContext> feedContextProvider =
    FutureProvider.autoDispose<FeedContext>((ref) async {
  final QuickFilter? quickFilter = ref.watch(quickFilterProvider);
  final bool useDeviceLocation = ref.watch(useDeviceLocationProvider);
  await ref.watch(
    userProfileControllerProvider.selectAsync(
      (profile) => (
        profile.defaultBudgetLevel,
        profile.defaultCompanion,
        profile.searchRadiusInMeters,
      ),
    ),
  );
  final UserProfile profile =
      await ref.read(userProfileControllerProvider.future);
  final ContextSensor sensor = ref.watch(contextSensorProvider);

  final GeoPoint? deviceLocation =
      useDeviceLocation ? await sensor.readLocation() : null;
  final GeoPoint userLocation = deviceLocation ?? manualZoneLocation;
  final WeatherCondition weather = await sensor.readWeather(userLocation);

  return FeedContext(
    context: RecommendationContextBuilder.build(
      profile: profile,
      now: ref.read(clockProvider)(),
      userLocation: userLocation,
      weather: weather,
      quickFilter: quickFilter,
    ),
    locationSource: deviceLocation == null
        ? LocationSourceKind.manualZone
        : LocationSourceKind.deviceGps,
  );
});

/// Lugares activos (con caché Offline-First).
final FutureProvider<List<Place>> placesProvider = FutureProvider<List<Place>>(
  (ref) async {
    final feedContext = await ref.watch(feedContextProvider.future);
    final places = await ref
        .watch(placeRepositoryProvider)
        .getActivePlaces(area: feedContext.searchArea);
    final now = ref.watch(clockProvider)();
    final timer = Timer(const Duration(hours: 6), () => ref.invalidateSelf());
    ref.onDispose(timer.cancel);
    final remote = await _fetchCuscoEvents(now);
    final events = remote.isNotEmpty ? remote : _cuscoEvents(now);
    return <Place>[
      ...places,
      ...events.where(
        (event) => !places.any((place) => place.id == event.id),
      ),
    ];
  },
);

/// Lugar por id, incluso fuera de la zona actual.
final placeByIdProvider = FutureProvider.autoDispose.family<Place?, String>(
  (ref, id) => ref.watch(placeRepositoryProvider).getPlaceById(id),
);

/// Feed ordenado (RF-07).
///
/// El vector se lee una sola vez por cálculo (`ref.read`), así el orden no
/// salta mientras el usuario hace scroll; se recalcula al cambiar el filtro,
/// el contexto o al refrescar. Los descartes se ocultan de inmediato en la
/// pantalla (RF-12).
final FutureProvider<List<RecommendationResult>> feedProvider =
    FutureProvider.autoDispose<List<RecommendationResult>>((ref) async {
  final FeedContext feedContext = await ref.watch(feedContextProvider.future);
  await ref.watch(
    userProfileControllerProvider.selectAsync(
      (profile) => profile.onboardingCompletedAt,
    ),
  );
  final List<Place> places = await ref.watch(placesProvider.future);
  final UserProfile profile =
      await ref.read(userProfileControllerProvider.future);
  final eventsOnly = ref.watch(quickFilterProvider) == QuickFilter.events;
  return ref.read(recommendationEngineProvider).rank(
        profile: profile,
        candidatePlaces: eventsOnly
            ? places
                .where((p) => p.tagVector.toTagWeights().containsKey('eventos'))
                .toList()
            : places,
        context: feedContext.context,
      );
});

// Agenda local con fechas publicadas. Las coordenadas señalan el recinto.
List<Place> _cuscoEvents(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final entries = <({
    String id,
    String name,
    String dates,
    String venue,
    DateTime end,
    double lat,
    double lon,
    String source,
    Map<String, double> tags
  })>[
    (
      id: '3ec63b2a-6001-4a22-8a32-000000000001',
      name: 'Los Príncipes Espirituales',
      dates: 'Exposición de Pablo Amaringo · 4 dic 2026 al 29 ene 2027',
      venue: 'Museo del Qorikancha, Cusco',
      end: DateTime(2027, 1, 29),
      lat: -13.5200,
      lon: -71.9753,
      source: 'https://www.agendacusco.com/agenda-cultural/',
      tags: {
        'arte': 1,
        'cultural': 1,
        'museo': 0.9,
        'mistico': 0.8,
        'eventos': 1,
      },
    ),
    (
      id: '3ec63b2a-6001-4a22-8a32-000000000002',
      name: 'Cusco recibe al Niño Dios',
      dates: 'Exposición de nacimientos · 4 dic 2026 al 2 feb 2027',
      venue: 'Salón Loreto del Templo de la Compañía de Jesús, Cusco',
      end: DateTime(2027, 2, 2),
      lat: -13.5163,
      lon: -71.9789,
      source: 'https://www.agendacusco.com/agenda-cultural/',
      tags: {'arte': 1, 'cultural': 1, 'tradicion_local': 1, 'eventos': 1},
    ),
    (
      id: '3ec63b2a-6001-4a22-8a32-000000000003',
      name: 'De la cámara oscura al píxel 200 de fotografía',
      dates: 'Inauguración · 4 ene 2027, 11:30 a. m.',
      venue: 'Plazoleta de las Nazarenias, Cusco',
      end: DateTime(2027, 1, 4),
      lat: -13.5115,
      lon: -71.9748,
      source: 'https://web.cusco.gob.pe/',
      tags: {'fotografico': 1, 'arte': 1, 'cultural': 1, 'eventos': 1},
    ),
  ];
  return [
    for (final e in entries)
      if (!today.isAfter(e.end) && !today.isBefore(DateTime(2026, 12, 4)))
        Place(
          id: e.id,
          name: e.name,
          category: PlaceCategoryCatalog.bySlug('turismo_cultura'),
          location: GeoPoint(latitude: e.lat, longitude: e.lon),
          priceLevel: 1,
          address: e.venue,
          description:
              '${e.dates}\nFuente: ${e.source}\nConsulta horarios y disponibilidad con el organizador.',
          tagVector: TagVector.fromTagWeights(e.tags),
        ),
  ];
}

// La agenda pública publica tarjetas con fecha y lugar. Solo se ubican en el
// mapa recintos con coordenadas conocidas.
Future<List<Place>> _fetchCuscoEvents(DateTime now) async {
  try {
    final response = await http
        .get(Uri.parse('https://www.agendacusco.com/agenda-cultural/'))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return [];
    final html = utf8.decode(response.bodyBytes);
    final cards =
        RegExp(r'<article class="ac-home-event-card">([\s\S]*?)</article>')
            .allMatches(html);
    String plain(String text) => text
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&#8217;', '’')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final months = <String, int>{
      'January': 1,
      'February': 2,
      'March': 3,
      'April': 4,
      'May': 5,
      'June': 6,
      'July': 7,
      'August': 8,
      'September': 9,
      'October': 10,
      'November': 11,
      'December': 12,
    };
    final datePattern = RegExp(r'(\d{1,2}) de (\w+) de (\d{4})');
    final venues = <String, GeoPoint>{
      'qorikancha': const GeoPoint(latitude: -13.5200, longitude: -71.9753),
      'compañía de jesús':
          const GeoPoint(latitude: -13.5163, longitude: -71.9789),
      'nazarenias': const GeoPoint(latitude: -13.5115, longitude: -71.9748),
    };
    final results = <Place>[];
    for (final card in cards) {
      final body = card.group(1)!;
      final link =
          RegExp(r'href="(https://www\.agendacusco\.com/evento/[^"]+)"')
              .firstMatch(body)
              ?.group(1);
      final title =
          RegExp(r'<h3>\s*<a[^>]*>([\s\S]*?)</a>').firstMatch(body)?.group(1);
      final dateText = RegExp(r'class="ac-home-event-date">([\s\S]*?)</div>')
          .firstMatch(body)
          ?.group(1);
      final venue = RegExp(r'<span>Lugar</span>([\s\S]*?)</div>')
          .firstMatch(body)
          ?.group(1);
      if (link == null || title == null || dateText == null || venue == null) {
        continue;
      }
      final dates = datePattern.allMatches(plain(dateText)).toList();
      if (dates.isEmpty) continue;
      final last = dates.last;
      final month = months[last.group(2)];
      if (month == null) continue;
      final end =
          DateTime(int.parse(last.group(3)!), month, int.parse(last.group(1)!));
      if (end.isBefore(DateTime(now.year, now.month, now.day))) continue;
      final placeName = plain(venue);
      GeoPoint? location;
      for (final entry in venues.entries) {
        if (placeName.toLowerCase().contains(entry.key)) location = entry.value;
      }
      if (location == null) continue;
      results.add(
        Place(
          id: const Uuid().v5(Namespace.url.value, link),
          name: plain(title),
          category: PlaceCategoryCatalog.bySlug('turismo_cultura'),
          location: location,
          priceLevel: 1,
          address: placeName,
          description: '${plain(dateText)}\nFuente: $link',
          tagVector: TagVector.fromTagWeights(
            {'cultural': 1, 'arte': 0.8, 'eventos': 1},
          ),
        ),
      );
    }
    return results;
  } catch (_) {
    return [];
  }
}
