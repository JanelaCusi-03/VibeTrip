/// Reglas que traducen las etiquetas de OpenStreetMap al modelo de VibeTrip:
/// categoría, vector de 48 etiquetas, precio y contexto (E8 §8.5).
library;

import 'package:uuid/uuid.dart';

import 'osm_place.dart';

/// Origen de los lugares importados (ENUM `place_source`).
const String osmSource = 'osm';

/// Fila con el mismo formato de `assets/seed/places.json`, más los campos
/// de origen (`source`, `source_id`, `district`, `needs_review`).
typedef PlaceRow = Map<String, Object?>;

/// UUID v5 determinista: el mismo elemento OSM produce siempre el mismo id,
/// así reimportar actualiza en lugar de duplicar.
String deterministicPlaceId(String sourceId) => const Uuid()
    .v5(Namespace.url.value, 'https://www.openstreetmap.org/$sourceId');

/// `null` si el elemento no corresponde a ninguna categoría de VibeTrip.
String? categorySlugFor(Map<String, String> tags) {
  final String? amenity = tags['amenity'];
  final String? tourism = tags['tourism'];
  final String? historic = tags['historic'];
  final String? leisure = tags['leisure'];
  final String? shop = tags['shop'];

  switch (amenity) {
    case 'restaurant' || 'fast_food':
      return 'restaurante';
    case 'cafe' || 'ice_cream':
      return 'cafeteria';
    case 'bar' || 'pub':
      return 'bar';
    case 'nightclub':
      return 'discoteca';
    case 'marketplace':
      return 'mercado';
  }
  switch (tourism) {
    case 'museum' || 'gallery':
      return 'museo';
    case 'viewpoint':
      return 'mirador';
  }
  if (historic != null) return 'sitio_historico';
  if (tourism == 'attraction') return 'sitio_historico';
  if (leisure == 'park' || leisure == 'garden') return 'parque';
  if (shop == 'craft' || shop == 'art' || shop == 'souvenir') {
    return 'artesania';
  }
  return null;
}

/// Pesos base por categoría; garantizan que ningún vector quede en cero.
const Map<String, Map<String, double>> _baseWeightsByCategory =
    <String, Map<String, double>>{
  'restaurante': <String, double>{'comida_local': 0.5, 'casual': 0.5},
  'cafeteria': <String, double>{
    'cafeteria': 1.0,
    'tranquilo': 0.6,
    'postres': 0.4,
    'solo_friendly': 0.5,
  },
  'bar': <String, double>{
    'bar': 1.0,
    'vida_nocturna': 0.7,
    'animado': 0.6,
    'bebidas_artesanales': 0.4,
    'para_grupos': 0.5,
  },
  'discoteca': <String, double>{
    'discoteca': 1.0,
    'vida_nocturna': 1.0,
    'animado': 0.9,
    'para_grupos': 0.7,
  },
  'mercado': <String, double>{
    'mercado': 1.0,
    'comida_local': 0.7,
    'street_food': 0.7,
    'economico': 0.8,
    'tradicion_local': 0.6,
  },
  'museo': <String, double>{'museo': 1.0, 'cultural': 0.9, 'tranquilo': 0.5},
  'mirador': <String, double>{
    'vista_panoramica': 1.0,
    'fotografico': 0.9,
    'aire_libre': 0.8,
  },
  'sitio_historico': <String, double>{
    'historico': 1.0,
    'cultural': 0.8,
    'fotografico': 0.5,
  },
  'parque': <String, double>{
    'naturaleza': 0.8,
    'aire_libre': 1.0,
    'tranquilo': 0.7,
    'familiar': 0.6,
    'economico': 0.6,
  },
  'artesania': <String, double>{
    'artesania': 1.0,
    'compras': 0.8,
    'arte': 0.5,
    'tradicion_local': 0.5,
  },
};

const Map<String, double> _attractionWeights = <String, double>{
  'fotografico': 0.8,
  'cultural': 0.6,
  'aire_libre': 0.5,
  'tradicion_local': 0.4,
};

const Set<String> _localCuisines = <String>{
  'peruvian',
  'regional',
  'local',
  'andean',
  'chicken',
  'grill',
  'seafood',
  'ceviche',
};

const Set<String> _internationalCuisines = <String>{
  'pizza',
  'italian',
  'burger',
  'american',
  'mexican',
  'chinese',
  'japanese',
  'sushi',
  'indian',
  'thai',
  'french',
  'international',
  'asian',
  'israeli',
  'mediterranean',
  'korean',
  'arab',
  'kebab',
  'spanish',
};

/// Vector de etiquetas (slug → peso en [0, 1]) a partir de las reglas.
///
/// Si dos reglas asignan la misma etiqueta se conserva el peso máximo.
Map<String, double> tagWeightsFor(
  String categorySlug,
  Map<String, String> tags,
) {
  final Map<String, double> weights = <String, double>{};
  void assign(String slug, double weight) {
    final double current = weights[slug] ?? 0;
    if (weight > current) weights[slug] = weight.clamp(0, 1).toDouble();
  }

  // Una atracción sin etiqueta `historic` no es necesariamente histórica.
  final bool isPlainAttraction = categorySlug == 'sitio_historico' &&
      tags['historic'] == null &&
      tags['tourism'] == 'attraction';
  (isPlainAttraction
          ? _attractionWeights
          : _baseWeightsByCategory[categorySlug])
      ?.forEach(assign);

  final Set<String> cuisines = (tags['cuisine'] ?? '')
      .toLowerCase()
      .split(RegExp(r'[;,]'))
      .map((cuisine) => cuisine.trim())
      .where((cuisine) => cuisine.isNotEmpty)
      .toSet();
  if (cuisines.any(_localCuisines.contains)) {
    assign('comida_local', 1.0);
    assign('tradicion_local', 0.6);
  }
  if (cuisines.any(_internationalCuisines.contains)) {
    assign('comida_internacional', 0.9);
  }
  if (cuisines.contains('coffee_shop')) assign('cafeteria', 0.9);
  if (cuisines.any(<String>{'cake', 'dessert', 'ice_cream'}.contains) ||
      tags['amenity'] == 'ice_cream') {
    assign('postres', 0.9);
  }
  if (tags['amenity'] == 'fast_food') {
    assign('street_food', 0.6);
    assign('economico', 0.7);
  }
  if (_isYesOrOnly(tags['diet:vegetarian']) ||
      _isYesOrOnly(tags['diet:vegan'])) {
    assign('vegetariano', 1.0);
  }
  if (tags['amenity'] == 'pub' || tags['microbrewery'] == 'yes') {
    assign('bebidas_artesanales', 0.8);
    assign('bohemio', 0.6);
  }
  if (tags['live_music'] == 'yes') assign('musica_en_vivo', 0.9);
  if (tags['karaoke'] == 'yes') assign('karaoke', 0.9);

  final String? historic = tags['historic'];
  if (historic == 'archaeological_site' || historic == 'ruins') {
    assign('mistico', 0.7);
    assign('aire_libre', 0.7);
  }
  if (historic == 'church' || tags['building'] == 'church') {
    assign('arquitectura', 0.9);
    assign('historico', 0.8);
  }
  if (historic == 'building' || historic == 'monument') {
    assign('arquitectura', 0.8);
  }
  if (tags['tourism'] == 'gallery') assign('arte', 1.0);

  if (tags['outdoor_seating'] == 'yes') assign('terraza', 0.8);
  if (tags['wheelchair'] == 'yes') assign('accesible', 0.9);
  final String? internet = tags['internet_access'];
  if (internet == 'wlan' || internet == 'yes' || internet == 'wifi') {
    assign('wifi_trabajo', 0.7);
  }
  if (tags['dog'] == 'yes') assign('pet_friendly', 0.8);
  return weights;
}

bool _isYesOrOnly(String? value) => value == 'yes' || value == 'only';

/// OSM casi nunca trae precio: valor por defecto por categoría (1-4).
int priceLevelFor(String categorySlug, Map<String, String> tags) {
  if (tags['fee'] == 'no') return 1;
  return switch (categorySlug) {
    'mercado' || 'parque' || 'mirador' => 1,
    'discoteca' => 3,
    'restaurante' when tags['amenity'] == 'fast_food' => 1,
    'cafeteria' when tags['amenity'] == 'ice_cream' => 1,
    'sitio_historico' when tags['historic'] == 'monument' => 1,
    _ => 2,
  };
}

bool isOutdoorFor(String categorySlug, Map<String, String> tags) =>
    categorySlug == 'mirador' ||
    categorySlug == 'parque' ||
    tags['historic'] == 'archaeological_site' ||
    tags['historic'] == 'ruins';

List<String> bestTimeBucketsFor(String categorySlug) => switch (categorySlug) {
      'bar' => <String>['evening', 'night'],
      'discoteca' => <String>['night'],
      'mirador' => <String>['morning', 'evening'],
      'restaurante' => <String>['afternoon', 'evening', 'night'],
      'cafeteria' => <String>['morning', 'afternoon'],
      'mercado' => <String>['morning'],
      _ => <String>['morning', 'afternoon'],
    };

List<String> companionFitFor(String categorySlug) => switch (categorySlug) {
      'bar' || 'discoteca' => <String>['friends', 'couple'],
      'parque' => <String>['family', 'friends', 'solo'],
      'cafeteria' => <String>['solo', 'couple', 'friends'],
      'mirador' => <String>['couple', 'solo', 'friends', 'family'],
      _ => <String>['solo', 'couple', 'friends', 'family'],
    };

const Map<String, String> _categoryLabels = <String, String>{
  'restaurante': 'Restaurante',
  'cafeteria': 'Cafetería',
  'bar': 'Bar',
  'discoteca': 'Discoteca',
  'mercado': 'Mercado',
  'museo': 'Museo',
  'mirador': 'Mirador',
  'sitio_historico': 'Sitio histórico',
  'parque': 'Parque',
  'artesania': 'Tienda de artesanía',
};

/// Frase de cada cocina: «Restaurante de …» / «Bar con …».
const Map<String, String> _cuisinePhrases = <String, String>{
  'peruvian': 'comida peruana',
  'regional': 'comida regional',
  'local': 'comida local',
  'andean': 'comida andina',
  'chicken': 'pollo a la brasa',
  'grill': 'parrillas',
  'seafood': 'pescados y mariscos',
  'pizza': 'pizzas',
  'italian': 'comida italiana',
  'burger': 'hamburguesas',
  'mexican': 'comida mexicana',
  'chinese': 'comida china',
  'japanese': 'comida japonesa',
  'sushi': 'sushi',
  'indian': 'comida india',
  'vegetarian': 'comida vegetariana',
  'vegan': 'comida vegana',
  'coffee_shop': 'café de especialidad',
  'international': 'comida internacional',
};

/// Descripción breve generada, p. ej. «Restaurante de comida peruana en San
/// Sebastián.» (OSM rara vez trae descripciones).
String descriptionFor(String categorySlug, OsmPlace place) {
  final String? osmDescription = place.tags['description'];
  if (osmDescription != null && osmDescription.trim().isNotEmpty) {
    return osmDescription.trim();
  }
  final String label = _categoryLabels[categorySlug] ?? 'Lugar';
  final String? firstCuisine = place.tags['cuisine']
      ?.split(';')
      .map((cuisine) => _cuisinePhrases[cuisine.trim().toLowerCase()])
      .whereType<String>()
      .firstOrNull;
  final String cuisinePart = switch (firstCuisine) {
    null => '',
    _ when categorySlug == 'restaurante' => ' de $firstCuisine',
    _ => ' con $firstCuisine',
  };
  return '$label$cuisinePart en ${place.district}.';
}

String? addressFor(OsmPlace place) {
  final String? street = place.tags['addr:street'];
  if (street == null) return null;
  final String? number = place.tags['addr:housenumber'];
  return <String>[
    if (number == null) street else '$street $number',
    place.district,
  ].join(', ');
}

/// `null` si el elemento no encaja en ninguna categoría.
PlaceRow? mapOsmPlace(OsmPlace place) {
  final String? categorySlug = categorySlugFor(place.tags);
  if (categorySlug == null) return null;
  final String? openingHours = place.tags['opening_hours'];
  return <String, Object?>{
    'id': deterministicPlaceId(place.sourceId),
    'source': osmSource,
    'source_id': place.sourceId,
    'district': place.district,
    'needs_review': true,
    'category_slug': categorySlug,
    'name': place.name,
    'description': descriptionFor(categorySlug, place),
    'address': addressFor(place),
    'latitude': place.latitude,
    'longitude': place.longitude,
    'price_level': priceLevelFor(categorySlug, place.tags),
    'estimated_cost': null,
    'is_outdoor': isOutdoorFor(categorySlug, place.tags),
    'best_time_buckets': bestTimeBucketsFor(categorySlug),
    'companion_fit': companionFitFor(categorySlug),
    'image_urls': const <String>[],
    'opening_hours': <String, String>{
      if (openingHours != null) 'osm': openingHours,
    },
    'tag_weights': tagWeightsFor(categorySlug, place.tags),
    'is_active': true,
  };
}
