import '../../../../core/data/json_reading.dart';
import '../../domain/entities/place.dart';
import '../../domain/entities/search_area.dart';
import '../../domain/repositories/place_repository.dart';
import '../datasources/place_local_cache_data_source.dart';
import '../datasources/place_remote_data_source.dart';
import '../models/place_json_mapper.dart';

/// Decorator (GoF) que agrega Offline-First a cualquier [PlaceRepository].
///
/// Política *network-first con respaldo*:
/// 1. Si la zona ya está en memoria y no se pide [forceRefresh], se devuelve.
///    La memoria se indexa por [SearchArea.cacheKey] (celdas de ~1 km), así
///    moverse unos metros no vuelve a descargar.
/// 2. Se consulta el repositorio decorado y se guarda una copia en disco.
/// 3. Si falla, se usa la copia en disco mientras tenga ≤ [maximumCacheAge]
///    (24 h, RNF-05), filtrada a la zona pedida; si no hay copia vigente se
///    lanza [PlacesUnavailableException].
class CachedPlaceRepository implements PlaceRepository {
  CachedPlaceRepository({
    required PlaceRepository decoratedRepository,
    required PlaceLocalCacheDataSource localCache,
    required DateTime Function() clock,
    this.maximumCacheAge = const Duration(hours: 24),
  })  : _decoratedRepository = decoratedRepository,
        _localCache = localCache,
        _clock = clock;

  static const String _wholeCatalogKey = '*';

  final PlaceRepository _decoratedRepository;
  final PlaceLocalCacheDataSource _localCache;
  final DateTime Function() _clock;
  final Duration maximumCacheAge;

  final Map<String, List<Place>> _placesInMemoryByZone =
      <String, List<Place>>{};

  /// `true` si la última respuesta salió de la caché en disco (sin red).
  bool isServingStaleData = false;

  @override
  Future<List<Place>> getActivePlaces({
    bool forceRefresh = false,
    SearchArea? area,
  }) async {
    final String zoneKey = area?.cacheKey ?? _wholeCatalogKey;
    final List<Place>? placesInMemory = _placesInMemoryByZone[zoneKey];
    if (placesInMemory != null && !forceRefresh) return placesInMemory;

    try {
      final List<Place> freshPlaces = area == null
          ? await _decoratedRepository.getActivePlaces(forceRefresh: true)
          : await _decoratedRepository.getActivePlaces(
              forceRefresh: true,
              area: area,
            );
      await _localCache.savePlaceRows(
        freshPlaces.map(PlaceJsonMapper.toJson).toList(),
        _clock(),
      );
      isServingStaleData = false;
      return _placesInMemoryByZone[zoneKey] = freshPlaces;
    } on Exception catch (error) {
      final List<JsonMap>? cachedRows = _freshCachedRows();
      if (cachedRows == null) throw PlacesUnavailableException(error);

      isServingStaleData = true;
      final List<JsonMap> rowsInZone =
          area == null ? cachedRows : nearestRowsWithin(cachedRows, area);
      return _placesInMemoryByZone[zoneKey] =
          rowsInZone.map(PlaceJsonMapper.fromJson).toList();
    }
  }

  @override
  Future<Place?> getPlaceById(String placeId) async {
    for (final List<Place> places in _placesInMemoryByZone.values) {
      for (final Place place in places) {
        if (place.id == placeId) return place;
      }
    }
    try {
      return await _decoratedRepository.getPlaceById(placeId);
    } on Exception catch (error) {
      final List<JsonMap>? cachedRows = _freshCachedRows();
      if (cachedRows == null) throw PlacesUnavailableException(error);
      for (final JsonMap row in cachedRows) {
        if (row['id'] == placeId) return PlaceJsonMapper.fromJson(row);
      }
      return null;
    }
  }

  List<JsonMap>? _freshCachedRows() {
    final CachedPlaceRows? cachedRows = _localCache.readPlaceRows();
    final bool isCacheFresh = cachedRows != null &&
        _clock().difference(cachedRows.savedAt) <= maximumCacheAge;
    return isCacheFresh ? cachedRows.placeRows : null;
  }
}
