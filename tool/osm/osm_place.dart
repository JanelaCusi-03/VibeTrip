/// Lugar tal como llega de OpenStreetMap, antes de mapearlo a VibeTrip.
library;

/// Elemento OSM con nombre, coordenadas, etiquetas y distrito.
class OsmPlace {
  const OsmPlace({
    required this.sourceId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.tags,
    required this.district,
  });

  /// `node/123`, `way/456` o `relation/789` (también es la URL en osm.org).
  final String sourceId;
  final String name;
  final double latitude;
  final double longitude;
  final Map<String, String> tags;

  /// Nombre limpio del distrito (sin el prefijo «Distrito de»).
  final String district;
}

/// Convierte la respuesta de la consulta por distritos de Overpass.
///
/// La consulta emite, por cada distrito, primero el área (`type: area`) y
/// luego sus lugares; por eso el distrito se asigna en orden. Un lugar que
/// cae en el borde de dos distritos se conserva solo la primera vez.
List<OsmPlace> parseOverpassResponse(Map<String, Object?> response) {
  final List<Object?> elements =
      (response['elements'] as List<Object?>?) ?? const <Object?>[];
  final Map<String, OsmPlace> placesBySourceId = <String, OsmPlace>{};
  String? currentDistrict;

  for (final Object? rawElement in elements) {
    final Map<String, Object?> element = rawElement! as Map<String, Object?>;
    final Map<String, String> tags = <String, String>{
      for (final MapEntry<String, Object?> entry
          in ((element['tags'] as Map<String, Object?>?) ??
                  const <String, Object?>{})
              .entries)
        entry.key: entry.value.toString(),
    };
    final String type = element['type']! as String;

    if (type == 'area') {
      currentDistrict = cleanDistrictName(tags['name'] ?? '');
      continue;
    }
    final String? name = tags['name']?.trim();
    final ({double latitude, double longitude})? point = _pointOf(element);
    if (currentDistrict == null ||
        name == null ||
        name.isEmpty ||
        point == null) {
      continue;
    }

    final String sourceId = '$type/${element['id']}';
    placesBySourceId.putIfAbsent(
      sourceId,
      () => OsmPlace(
        sourceId: sourceId,
        name: name,
        latitude: point.latitude,
        longitude: point.longitude,
        tags: tags,
        district: currentDistrict!,
      ),
    );
  }
  return placesBySourceId.values.toList();
}

/// Nodos traen `lat/lon`; vías y relaciones traen `center` (`out center`).
({double latitude, double longitude})? _pointOf(Map<String, Object?> element) {
  final Map<String, Object?>? center =
      element['center'] as Map<String, Object?>?;
  final Object? latitude = element['lat'] ?? center?['lat'];
  final Object? longitude = element['lon'] ?? center?['lon'];
  if (latitude is! num || longitude is! num) return null;
  return (latitude: latitude.toDouble(), longitude: longitude.toDouble());
}

/// «Distrito de Cusco» → «Cusco».
String cleanDistrictName(String rawName) =>
    rawName.replaceFirst(RegExp(r'^Distrito de\s+'), '').trim();
