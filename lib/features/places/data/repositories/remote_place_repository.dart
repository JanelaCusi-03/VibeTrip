import '../../../../core/data/json_reading.dart';
import '../../domain/entities/place.dart';
import '../../domain/entities/search_area.dart';
import '../../domain/repositories/place_repository.dart';
import '../datasources/place_remote_data_source.dart';
import '../models/place_json_mapper.dart';

/// Repositorio que siempre consulta el origen remoto (sin caché).
class RemotePlaceRepository implements PlaceRepository {
  const RemotePlaceRepository(this._remoteDataSource);

  final PlaceRemoteDataSource _remoteDataSource;

  @override
  Future<List<Place>> getActivePlaces({
    bool forceRefresh = false,
    SearchArea? area,
  }) async {
    final List<JsonMap> placeRows =
        await _remoteDataSource.fetchActivePlaceRows(area: area);
    return placeRows
        .map(PlaceJsonMapper.fromJson)
        .where((place) => place.isActive)
        .toList();
  }

  @override
  Future<Place?> getPlaceById(String placeId) async {
    final JsonMap? row = await _remoteDataSource.fetchPlaceRowById(placeId);
    if (row == null) return null;
    final Place place = PlaceJsonMapper.fromJson(row);
    return place.isActive ? place : null;
  }
}
