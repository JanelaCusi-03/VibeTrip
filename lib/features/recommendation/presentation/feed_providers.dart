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
    final places = await ref.watch(placeRepositoryProvider).getActivePlaces();
    final now = ref.watch(clockProvider)();
    final events = _cuscoEvents(now);
    return <Place>[
      ...places,
      ...events.where(
        (event) => !places.any((place) => place.id == event.id),
      )
    ];
  },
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
  return ref.read(recommendationEngineProvider).rank(
        profile: profile,
        candidatePlaces: places,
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
        'eventos': 1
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
