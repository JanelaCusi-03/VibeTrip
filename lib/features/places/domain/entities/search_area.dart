import '../../../../core/domain/geo_distance.dart';

/// Zona circular de búsqueda de candidatos (centro + radio).
///
/// Con miles de lugares la app ya no descarga el catálogo completo: pide
/// solo los de esta zona, como máximo [maximumCandidates] (RNF-01).
class SearchArea {
  const SearchArea({required this.center, required this.radiusInMeters})
      : assert(radiusInMeters > 0);

  static const int maximumCandidates = 500;

  /// Tamaño de celda de la caché por zona: ~1,1 km en latitud.
  static const double cacheCellInDegrees = 0.01;

  final GeoPoint center;
  final int radiusInMeters;

  bool contains(GeoPoint point) =>
      computeHaversineDistanceInMeters(center, point) <= radiusInMeters;

  /// Clave de caché: el centro se redondea a una celda de ~1 km para que
  /// moverse unos metros no invalide los resultados ya descargados.
  String get cacheKey {
    String cell(double degrees) =>
        (degrees / cacheCellInDegrees).round().toString();
    return '${cell(center.latitude)}:${cell(center.longitude)}:$radiusInMeters';
  }

  @override
  bool operator ==(Object other) =>
      other is SearchArea &&
      other.center == center &&
      other.radiusInMeters == radiusInMeters;

  @override
  int get hashCode => Object.hash(center, radiusInMeters);

  @override
  String toString() => 'SearchArea($center, ${radiusInMeters}m)';
}
