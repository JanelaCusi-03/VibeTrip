import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/data/json_reading.dart';
import '../../../../core/domain/geo_distance.dart';
import '../../domain/entities/search_area.dart';

/// Origen "remoto" de las filas de `places` (Supabase o seed empaquetado).
abstract interface class PlaceRemoteDataSource {
  /// Con [area], solo las filas de esa zona, de la más cercana a la más
  /// lejana y como máximo [SearchArea.maximumCandidates].
  Future<List<JsonMap>> fetchActivePlaceRows({SearchArea? area});

  /// `null` si no existe.
  Future<JsonMap?> fetchPlaceRowById(String placeId);
}

/// Lee los JSON de `assets/seed/` (modo local, sin backend configurado):
/// los 18 lugares curados y, si se indica, los importados de OpenStreetMap.
class SeedPlaceDataSource implements PlaceRemoteDataSource {
  const SeedPlaceDataSource(this._loadSeedJson, {this.loadImportedJson});

  static const String assetPath = 'assets/seed/places.json';
  static const String importedAssetPath = 'assets/seed/places_osm.json';

  /// Normalmente `() => rootBundle.loadString(assetPath)`; inyectable en pruebas.
  final Future<String> Function() _loadSeedJson;

  /// Normalmente `() => rootBundle.loadString(importedAssetPath)`.
  final Future<String> Function()? loadImportedJson;

  Future<List<JsonMap>> _loadAllActiveRows() async {
    final List<JsonMap> rows = <JsonMap>[
      ..._activeRowsOf(await _loadSeedJson()),
      if (loadImportedJson != null) ..._activeRowsOf(await loadImportedJson!()),
    ];
    return rows;
  }

  static List<JsonMap> _activeRowsOf(String encodedDocument) {
    final JsonMap seedDocument = jsonDecode(encodedDocument) as JsonMap;
    return seedDocument
        .read<List<Object?>>('places')
        .cast<JsonMap>()
        .where((row) => row['is_active'] != false)
        .toList();
  }

  @override
  Future<List<JsonMap>> fetchActivePlaceRows({SearchArea? area}) async {
    final List<JsonMap> rows = await _loadAllActiveRows();
    if (area == null) return rows;
    return nearestRowsWithin(rows, area);
  }

  @override
  Future<JsonMap?> fetchPlaceRowById(String placeId) async {
    for (final JsonMap row in await _loadAllActiveRows()) {
      if (row['id'] == placeId) return row;
    }
    return null;
  }
}

/// Filtra [rows] a las que están dentro de [area], de la más cercana a la
/// más lejana, con el mismo tope que la RPC `places_nearby`.
List<JsonMap> nearestRowsWithin(List<JsonMap> rows, SearchArea area) {
  final List<({JsonMap row, double distance})> inside =
      <({JsonMap row, double distance})>[];
  for (final JsonMap row in rows) {
    final double distance = computeHaversineDistanceInMeters(
      area.center,
      GeoPoint(
        latitude: row.readDouble('latitude'),
        longitude: row.readDouble('longitude'),
      ),
    );
    if (distance <= area.radiusInMeters) {
      inside.add((row: row, distance: distance));
    }
  }
  inside.sort((a, b) => a.distance.compareTo(b.distance));
  return <JsonMap>[
    for (final ({JsonMap row, double distance}) entry
        in inside.take(SearchArea.maximumCandidates))
      entry.row,
  ];
}

/// Lee la tabla `places` vía PostgREST, uniendo el slug de su categoría.
class SupabasePlaceDataSource implements PlaceRemoteDataSource {
  const SupabasePlaceDataSource(this._client);

  final SupabaseClient _client;

  static const String selectedColumns =
      'id, name, description, address, latitude, longitude, price_level, '
      'estimated_cost, is_outdoor, best_time_buckets, companion_fit, '
      'rating_average, rating_count, image_urls, tag_weights, is_active, '
      'source, source_id, district, needs_review, categories(slug)';

  @override
  Future<List<JsonMap>> fetchActivePlaceRows({SearchArea? area}) async {
    if (area != null) {
      // RPC con PostGIS (ST_DWithin): solo la zona, máximo 500 lugares.
      final List<JsonMap> rows = await _client.rpc<List<JsonMap>>(
        'places_nearby',
        params: <String, Object?>{
          'lat': area.center.latitude,
          'lon': area.center.longitude,
          'radius_m': area.radiusInMeters,
          'max_results': SearchArea.maximumCandidates,
        },
      ).select(selectedColumns);
      return rows;
    }
    final List<JsonMap> rows = await _client
        .from('places')
        .select(selectedColumns)
        .eq('is_active', true);
    return rows;
  }

  @override
  Future<JsonMap?> fetchPlaceRowById(String placeId) => _client
      .from('places')
      .select(selectedColumns)
      .eq('id', placeId)
      .eq('is_active', true)
      .maybeSingle();
}
