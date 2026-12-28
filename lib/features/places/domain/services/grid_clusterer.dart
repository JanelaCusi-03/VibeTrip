import 'dart:math' as math;

import '../../../../core/domain/geo_distance.dart';
import '../entities/place.dart';

/// Grupo de lugares cercanos que el mapa dibuja como un solo pin (RF-13).
class PlaceCluster {
  PlaceCluster(List<Place> places)
      : assert(places.isNotEmpty),
        places = List<Place>.unmodifiable(places);

  final List<Place> places;

  bool get isSingle => places.length == 1;

  int get size => places.length;

  /// Centroide de los lugares del grupo.
  GeoPoint get center {
    double latitudeSum = 0;
    double longitudeSum = 0;
    for (final Place place in places) {
      latitudeSum += place.location.latitude;
      longitudeSum += place.location.longitude;
    }
    return GeoPoint(
      latitude: latitudeSum / places.length,
      longitude: longitudeSum / places.length,
    );
  }
}

/// Agrupamiento por cuadrícula dependiente del zoom.
///
/// En cada nivel de zoom el mundo mide `256 · 2^zoom` píxeles; los lugares
/// que caen en la misma celda de [cellSizeInPixels] se agrupan. Es O(n) y
/// determinista, suficiente para los ≤ 500 candidatos de una zona.
class GridClusterer {
  const GridClusterer({
    this.cellSizeInPixels = 96,
    this.maximumClusteringZoom = 17,
  });

  final double cellSizeInPixels;

  /// Desde este zoom (calles) se muestran todos los pines sin agrupar.
  final double maximumClusteringZoom;

  /// Tamaño de la celda en grados de longitud para [zoom].
  double cellSizeInDegrees(double zoom) =>
      360 * cellSizeInPixels / (256 * math.pow(2, zoom));

  List<PlaceCluster> cluster(List<Place> places, {required double zoom}) {
    if (zoom >= maximumClusteringZoom) {
      return <PlaceCluster>[
        for (final Place place in places) PlaceCluster(<Place>[place]),
      ];
    }
    final double cellSize = cellSizeInDegrees(zoom);
    final Map<(int, int), List<Place>> cells = <(int, int), List<Place>>{};
    for (final Place place in places) {
      final (int, int) cell = (
        (place.location.latitude / cellSize).floor(),
        (place.location.longitude / cellSize).floor(),
      );
      cells.putIfAbsent(cell, () => <Place>[]).add(place);
    }
    return <PlaceCluster>[
      for (final List<Place> cellPlaces in cells.values)
        PlaceCluster(cellPlaces),
    ];
  }
}
