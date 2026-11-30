/// Elimina lugares repetidos: entre los importados y contra el seed curado.
library;

import 'dart:math' as math;

import 'osm_place_mapper.dart';

/// Mismo nombre normalizado y a menos de esta distancia = mismo lugar.
/// Es holgado porque las coordenadas del seed curado son aproximadas.
const double duplicateDistanceInMeters = 150;

/// Elementos OSM que repiten un lugar curado con otro nombre y que las
/// reglas no detectan. Se revisan a mano.
const Map<String, String> knownCuratedDuplicates = <String, String>{
  'way/66325451': 'Mercado Central de San Pedro',
};

/// Sitios extensos (Sacsayhuamán, parques) suelen estar en OSM como nodo y
/// como polígono, con centros separados por cientos de metros.
const double extensiveSiteDuplicateDistanceInMeters = 600;

const Set<String> _extensiveCategories = <String>{
  'sitio_historico',
  'parque',
  'mirador',
};

/// Minúsculas, sin tildes ni signos y sin espacios repetidos.
String normalizePlaceName(String name) {
  const Map<String, String> accents = <String, String>{
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
  };
  final String lowered = name.toLowerCase();
  final StringBuffer buffer = StringBuffer();
  for (final String character in lowered.split('')) {
    buffer.write(accents[character] ?? character);
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Haversine (misma fórmula que `lib/core/domain/geo_distance.dart`).
double distanceInMeters(PlaceRow a, PlaceRow b) {
  double radians(double degrees) => degrees * math.pi / 180;
  final double lat1 = radians((a['latitude']! as num).toDouble());
  final double lat2 = radians((b['latitude']! as num).toDouble());
  final double deltaLat = lat2 - lat1;
  final double deltaLon = radians(
    (b['longitude']! as num).toDouble() - (a['longitude']! as num).toDouble(),
  );
  final double h = math.pow(math.sin(deltaLat / 2), 2) +
      math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(deltaLon / 2), 2);
  return 6371008.8 * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
}

/// Distancia máxima cuando un nombre contiene al otro («Cristo Blanco» y
/// «Cristo Blanco Mirador»).
const double containedNameDuplicateDistanceInMeters = 200;

bool isSamePlace(PlaceRow a, PlaceRow b) {
  final String nameA = normalizePlaceName(a['name']! as String);
  final String nameB = normalizePlaceName(b['name']! as String);
  final double distance = distanceInMeters(a, b);

  if (nameA == nameB) {
    final bool isExtensive =
        _extensiveCategories.contains(a['category_slug']) &&
            a['category_slug'] == b['category_slug'];
    return distance <
        (isExtensive
            ? extensiveSiteDuplicateDistanceInMeters
            : duplicateDistanceInMeters);
  }
  final String shorter = nameA.length <= nameB.length ? nameA : nameB;
  final String longer = identical(shorter, nameA) ? nameB : nameA;
  return shorter.length >= 8 &&
      _containsWholeWords(longer, shorter) &&
      a['category_slug'] == b['category_slug'] &&
      distance < containedNameDuplicateDistanceInMeters;
}

bool _containsWholeWords(String text, String words) =>
    ' $text '.contains(' $words ');

/// Resultado de la deduplicación, con conteos para el reporte.
class DeduplicationResult {
  const DeduplicationResult({
    required this.places,
    required this.droppedAsCuratedDuplicates,
    required this.droppedAsImportedDuplicates,
  });

  final List<PlaceRow> places;
  final int droppedAsCuratedDuplicates;
  final int droppedAsImportedDuplicates;
}

/// Quita los importados que repiten un lugar curado (el curado gana porque
/// tiene descripción y pesos revisados por el equipo) y los que se repiten
/// entre sí (gana el que tiene más etiquetas).
DeduplicationResult deduplicatePlaces({
  required List<PlaceRow> importedPlaces,
  required List<PlaceRow> curatedPlaces,
}) {
  int droppedAsCurated = 0;
  int droppedAsImported = 0;

  final List<PlaceRow> sortedByRichness = <PlaceRow>[...importedPlaces]
    ..sort((a, b) {
      final int byTags = _tagCount(b).compareTo(_tagCount(a));
      return byTags != 0
          ? byTags
          : (a['source_id']! as String).compareTo(b['source_id']! as String);
    });

  final Map<String, List<PlaceRow>> keptByName = <String, List<PlaceRow>>{};
  for (final PlaceRow place in sortedByRichness) {
    if (knownCuratedDuplicates.containsKey(place['source_id']) ||
        curatedPlaces.any((curated) => isSamePlace(curated, place))) {
      droppedAsCurated++;
      continue;
    }
    final String key = normalizePlaceName(place['name']! as String);
    final List<PlaceRow> sameName =
        keptByName.putIfAbsent(key, () => <PlaceRow>[]);
    if (sameName.any((kept) => isSamePlace(kept, place))) {
      droppedAsImported++;
      continue;
    }
    sameName.add(place);
  }

  final List<PlaceRow> kept = <PlaceRow>[
    for (final List<PlaceRow> group in keptByName.values) ...group,
  ]..sort((a, b) => (a['id']! as String).compareTo(b['id']! as String));

  return DeduplicationResult(
    places: kept,
    droppedAsCuratedDuplicates: droppedAsCurated,
    droppedAsImportedDuplicates: droppedAsImported,
  );
}

int _tagCount(PlaceRow place) =>
    (place['tag_weights']! as Map<String, Object?>).length;
