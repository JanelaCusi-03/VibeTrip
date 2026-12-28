import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../tool/generate_seed_sql.dart';
import '../../tool/osm/osm_place.dart';
import '../../tool/osm/osm_place_mapper.dart';
import '../../tool/osm/overpass_client.dart';
import '../../tool/osm/place_deduplicator.dart';

OsmPlace osmPlace(
  Map<String, String> tags, {
  String sourceId = 'node/1',
  String name = 'Lugar',
  double latitude = -13.5167,
  double longitude = -71.9788,
  String district = 'Cusco',
}) =>
    OsmPlace(
      sourceId: sourceId,
      name: name,
      latitude: latitude,
      longitude: longitude,
      tags: <String, String>{'name': name, ...tags},
      district: district,
    );

PlaceRow row({
  required String name,
  String sourceId = 'node/1',
  String category = 'restaurante',
  double latitude = -13.5167,
  double longitude = -71.9788,
  Map<String, double> tagWeights = const <String, double>{'casual': 0.5},
}) =>
    <String, Object?>{
      'id': deterministicPlaceId(sourceId),
      'source_id': sourceId,
      'name': name,
      'category_slug': category,
      'latitude': latitude,
      'longitude': longitude,
      'tag_weights': tagWeights,
    };

void main() {
  group('parseOverpassResponse', () {
    test('asigna el distrito del área anterior y usa center en vías', () {
      final List<OsmPlace> places = parseOverpassResponse(<String, Object?>{
        'elements': <Object?>[
          <String, Object?>{
            'type': 'area',
            'tags': <String, Object?>{'name': 'Distrito de Cusco'},
          },
          <String, Object?>{
            'type': 'node',
            'id': 10,
            'lat': -13.51,
            'lon': -71.97,
            'tags': <String, Object?>{'name': 'Café A', 'amenity': 'cafe'},
          },
          <String, Object?>{
            'type': 'area',
            'tags': <String, Object?>{'name': 'San Jerónimo'},
          },
          <String, Object?>{
            'type': 'way',
            'id': 20,
            'center': <String, Object?>{'lat': -13.55, 'lon': -71.87},
            'tags': <String, Object?>{'name': 'Parque B', 'leisure': 'park'},
          },
          // Repetido en el borde de dos distritos: se conserva el primero.
          <String, Object?>{
            'type': 'node',
            'id': 10,
            'lat': -13.51,
            'lon': -71.97,
            'tags': <String, Object?>{'name': 'Café A', 'amenity': 'cafe'},
          },
          // Sin nombre o sin coordenadas: se descarta.
          <String, Object?>{
            'type': 'node',
            'id': 30,
            'lat': -13.5,
            'lon': -71.9,
            'tags': <String, Object?>{'amenity': 'bar'},
          },
          <String, Object?>{
            'type': 'way',
            'id': 40,
            'tags': <String, Object?>{'name': 'Sin centro'},
          },
        ],
      });

      expect(places, hasLength(2));
      expect(places[0].sourceId, 'node/10');
      expect(places[0].district, 'Cusco');
      expect(places[1].sourceId, 'way/20');
      expect(places[1].district, 'San Jerónimo');
      expect(places[1].latitude, -13.55);
    });

    test('ignora lugares que llegan antes de cualquier distrito', () {
      expect(
        parseOverpassResponse(<String, Object?>{
          'elements': <Object?>[
            <String, Object?>{
              'type': 'node',
              'id': 1,
              'lat': -13.5,
              'lon': -71.9,
              'tags': <String, Object?>{'name': 'X'},
            },
          ],
        }),
        isEmpty,
      );
      expect(parseOverpassResponse(<String, Object?>{}), isEmpty);
    });

    test('cleanDistrictName quita el prefijo', () {
      expect(cleanDistrictName('Distrito de Cusco'), 'Cusco');
      expect(cleanDistrictName('Wanchaq'), 'Wanchaq');
    });
  });

  group('Mapeo de categorías (E8 §8.5)', () {
    final Map<Map<String, String>, String?> cases =
        <Map<String, String>, String?>{
      <String, String>{'amenity': 'restaurant'}: 'restaurante',
      <String, String>{'amenity': 'fast_food'}: 'restaurante',
      <String, String>{'amenity': 'cafe'}: 'cafeteria',
      <String, String>{'amenity': 'ice_cream'}: 'cafeteria',
      <String, String>{'amenity': 'bar'}: 'bar',
      <String, String>{'amenity': 'pub'}: 'bar',
      <String, String>{'amenity': 'nightclub'}: 'discoteca',
      <String, String>{'amenity': 'marketplace'}: 'mercado',
      <String, String>{'tourism': 'museum'}: 'museo',
      <String, String>{'tourism': 'gallery'}: 'museo',
      <String, String>{'tourism': 'viewpoint'}: 'mirador',
      <String, String>{'historic': 'church'}: 'sitio_historico',
      <String, String>{'tourism': 'attraction'}: 'sitio_historico',
      <String, String>{'leisure': 'park'}: 'parque',
      <String, String>{'leisure': 'garden'}: 'parque',
      <String, String>{'shop': 'craft'}: 'artesania',
      <String, String>{'shop': 'souvenir'}: 'artesania',
      <String, String>{'shop': 'bakery'}: null,
      // amenity tiene prioridad: un restaurante en una casona histórica.
      <String, String>{'amenity': 'restaurant', 'historic': 'building'}:
          'restaurante',
    };
    cases.forEach((tags, expected) {
      test('$tags → $expected', () {
        expect(categorySlugFor(tags), expected);
      });
    });
  });

  group('Vector de etiquetas', () {
    test('cocina local, vegetariano, terraza, accesible, wifi y mascotas', () {
      final Map<String, double> weights =
          tagWeightsFor('restaurante', <String, String>{
        'cuisine': 'peruvian;pizza',
        'diet:vegetarian': 'yes',
        'outdoor_seating': 'yes',
        'wheelchair': 'yes',
        'internet_access': 'wlan',
        'dog': 'yes',
      });
      expect(weights['comida_local'], 1.0);
      expect(weights['tradicion_local'], 0.6);
      expect(weights['comida_internacional'], 0.9);
      expect(weights['vegetariano'], 1.0);
      expect(weights['terraza'], 0.8);
      expect(weights['accesible'], 0.9);
      expect(weights['wifi_trabajo'], 0.7);
      expect(weights['pet_friendly'], 0.8);
      expect(weights['casual'], 0.5);
    });

    test('con dos reglas para la misma etiqueta gana el peso máximo', () {
      // Base de restaurante: comida_local 0.5; cocina peruana: 1.0.
      expect(
        tagWeightsFor('restaurante', <String, String>{'cuisine': 'peruvian'})[
            'comida_local'],
        1.0,
      );
    });

    test('todos los pesos están en [0, 1] y nunca queda un vector vacío', () {
      for (final String category in <String>[
        'restaurante',
        'cafeteria',
        'bar',
        'discoteca',
        'mercado',
        'museo',
        'mirador',
        'sitio_historico',
        'parque',
        'artesania',
      ]) {
        final Map<String, double> weights =
            tagWeightsFor(category, const <String, String>{});
        expect(weights, isNotEmpty, reason: category);
        expect(
          weights.values,
          everyElement(inInclusiveRange(0, 1)),
          reason: category,
        );
      }
    });

    test('una atracción sin historic no se marca como histórica', () {
      final Map<String, double> weights = tagWeightsFor(
        'sitio_historico',
        <String, String>{'tourism': 'attraction'},
      );
      expect(weights.containsKey('historico'), isFalse);
      expect(weights['fotografico'], 0.8);
    });

    test('sitio arqueológico, iglesia, galería, pub, música y postres', () {
      expect(
        tagWeightsFor(
          'sitio_historico',
          <String, String>{'historic': 'archaeological_site'},
        ),
        containsPair('mistico', 0.7),
      );
      expect(
        tagWeightsFor(
          'sitio_historico',
          <String, String>{'historic': 'church'},
        ),
        containsPair('arquitectura', 0.9),
      );
      expect(
        tagWeightsFor('museo', <String, String>{'tourism': 'gallery'}),
        containsPair('arte', 1.0),
      );
      final Map<String, double> pub = tagWeightsFor(
        'bar',
        <String, String>{
          'amenity': 'pub',
          'live_music': 'yes',
          'karaoke': 'yes',
        },
      );
      expect(pub['bebidas_artesanales'], 0.8);
      expect(pub['musica_en_vivo'], 0.9);
      expect(pub['karaoke'], 0.9);
      expect(
        tagWeightsFor('cafeteria', <String, String>{'amenity': 'ice_cream'}),
        containsPair('postres', 0.9),
      );
      expect(
        tagWeightsFor('restaurante', <String, String>{'amenity': 'fast_food'}),
        containsPair('street_food', 0.6),
      );
    });
  });

  group('Precio, contexto y textos', () {
    test('precio por categoría y fee=no', () {
      expect(priceLevelFor('mercado', const <String, String>{}), 1);
      expect(priceLevelFor('discoteca', const <String, String>{}), 3);
      expect(priceLevelFor('restaurante', const <String, String>{}), 2);
      expect(
        priceLevelFor('restaurante', <String, String>{'amenity': 'fast_food'}),
        1,
      );
      expect(
        priceLevelFor(
          'sitio_historico',
          <String, String>{'historic': 'monument'},
        ),
        1,
      );
      expect(priceLevelFor('museo', <String, String>{'fee': 'no'}), 1);
    });

    test('exterior, franjas y compañía', () {
      expect(isOutdoorFor('mirador', const <String, String>{}), isTrue);
      expect(isOutdoorFor('museo', const <String, String>{}), isFalse);
      expect(
        isOutdoorFor(
          'sitio_historico',
          <String, String>{'historic': 'archaeological_site'},
        ),
        isTrue,
      );
      expect(bestTimeBucketsFor('discoteca'), <String>['night']);
      expect(companionFitFor('bar'), contains('friends'));
      expect(bestTimeBucketsFor('museo'), isNotEmpty);
    });

    test('descripción generada y dirección', () {
      expect(
        descriptionFor(
          'restaurante',
          osmPlace(
            <String, String>{'cuisine': 'peruvian'},
            district: 'Santiago',
          ),
        ),
        'Restaurante de comida peruana en Santiago.',
      );
      expect(
        descriptionFor('bar', osmPlace(<String, String>{'cuisine': 'pizza'})),
        'Bar con pizzas en Cusco.',
      );
      expect(
        descriptionFor(
          'museo',
          osmPlace(<String, String>{'description': ' Casa museo '}),
        ),
        'Casa museo',
      );
      expect(
        addressFor(
          osmPlace(<String, String>{
            'addr:street': 'Calle Hatun Rumiyoq',
            'addr:housenumber': '480',
          }),
        ),
        'Calle Hatun Rumiyoq 480, Cusco',
      );
      expect(addressFor(osmPlace(const <String, String>{})), isNull);
    });

    test('mapOsmPlace arma una fila completa o null', () {
      final PlaceRow? mapped = mapOsmPlace(
        osmPlace(
          <String, String>{
            'amenity': 'cafe',
            'opening_hours': 'Mo-Su 08:00-20:00',
          },
          sourceId: 'node/42',
        ),
      );
      expect(mapped, isNotNull);
      expect(mapped!['source'], 'osm');
      expect(mapped['source_id'], 'node/42');
      expect(mapped['needs_review'], isTrue);
      expect(mapped['category_slug'], 'cafeteria');
      expect(
        mapped['opening_hours'],
        <String, String>{'osm': 'Mo-Su 08:00-20:00'},
      );
      expect(mapOsmPlace(osmPlace(<String, String>{'shop': 'bakery'})), isNull);
    });

    test('el id es UUID v5 y determinista', () {
      final String id = deterministicPlaceId('node/123');
      expect(id, deterministicPlaceId('node/123'));
      expect(id, isNot(deterministicPlaceId('node/124')));
      expect(
        id,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );
    });
  });

  group('Deduplicación', () {
    test('normaliza tildes, mayúsculas y signos', () {
      expect(normalizePlaceName('  Café  Ñaña´s! '), 'cafe nana s');
    });

    test('el curado gana y los importados repetidos se eliminan', () {
      final List<PlaceRow> curated = <PlaceRow>[
        row(name: 'Cicciolina', sourceId: 'curado'),
      ];
      final DeduplicationResult result = deduplicatePlaces(
        curatedPlaces: curated,
        importedPlaces: <PlaceRow>[
          row(name: 'CICCIOLINA', sourceId: 'node/1', latitude: -13.5168),
          row(name: 'Bar X', sourceId: 'node/2'),
          // Mismo nombre a < 150 m: duplicado; gana el que tiene más etiquetas.
          row(
            name: 'Bar X',
            sourceId: 'way/3',
            latitude: -13.5170,
            tagWeights: <String, double>{'bar': 1, 'animado': 0.6},
          ),
          // Mismo nombre lejos: son locales distintos.
          row(name: 'Bar X', sourceId: 'node/4', latitude: -13.60),
        ],
      );
      expect(result.droppedAsCuratedDuplicates, 1);
      expect(result.droppedAsImportedDuplicates, 1);
      expect(
        result.places.map((place) => place['source_id']),
        unorderedEquals(<String>['way/3', 'node/4']),
      );
    });

    test('sitios extensos y nombres contenidos', () {
      final DeduplicationResult result = deduplicatePlaces(
        curatedPlaces: <PlaceRow>[
          row(name: 'Cristo Blanco', sourceId: 'c1', category: 'mirador'),
        ],
        importedPlaces: <PlaceRow>[
          row(
            name: 'Cristo Blanco Mirador',
            sourceId: 'node/1',
            category: 'mirador',
            latitude: -13.5180,
          ),
          row(
            name: 'Sacsayhuamán',
            sourceId: 'node/2',
            category: 'sitio_historico',
          ),
          row(
            name: 'Sacsayhuaman',
            sourceId: 'way/3',
            category: 'sitio_historico',
            latitude: -13.5200, // ~370 m, mismo sitio extenso
          ),
          // Nombre corto contenido: no basta para considerarlo duplicado.
          row(name: 'Inka', sourceId: 'node/5', latitude: -13.5168),
          row(name: 'Inka Grill', sourceId: 'node/6'),
        ],
      );
      expect(result.droppedAsCuratedDuplicates, 1);
      expect(result.droppedAsImportedDuplicates, 1);
      expect(result.places, hasLength(3));
    });

    test('la lista de duplicados conocidos se descarta siempre', () {
      final String knownId = knownCuratedDuplicates.keys.first;
      final DeduplicationResult result = deduplicatePlaces(
        curatedPlaces: const <PlaceRow>[],
        importedPlaces: <PlaceRow>[row(name: 'Mercado', sourceId: knownId)],
      );
      expect(result.places, isEmpty);
      expect(result.droppedAsCuratedDuplicates, 1);
    });
  });

  group('Overpass', () {
    test('la consulta cubre los distritos de la provincia de Cusco', () {
      final String query = buildDistrictsQuery();
      for (final String district in <String>[
        'San Sebasti.n',
        'San Jer.nimo',
        'Wanchaq',
        'Saylla',
        'Ccorca',
      ]) {
        expect(query, contains(district));
      }
      expect(query, contains('["admin_level"="4"]'));
      expect(query, contains('out center tags'));
    });

    test('reintenta con espera exponencial y rota servidores', () async {
      final List<String> calledHosts = <String>[];
      final List<Duration> waits = <Duration>[];
      int calls = 0;
      final MockClient client = MockClient((request) async {
        calledHosts.add(request.url.host);
        calls++;
        if (calls < 3) return http.Response('ocupado', 504);
        return http.Response(
          jsonEncode(<String, Object?>{'elements': <Object?>[]}),
          200,
        );
      });

      final Map<String, Object?> response = await fetchOverpass(
        'consulta',
        client: client,
        sleep: (duration) async => waits.add(duration),
      );

      expect(response['elements'], isEmpty);
      expect(calledHosts.toSet(), hasLength(3));
      expect(waits, <Duration>[
        const Duration(seconds: 2),
        const Duration(seconds: 4),
      ]);
    });

    test('tras agotar los intentos lanza una excepción', () async {
      final MockClient client =
          MockClient((request) async => throw http.ClientException('sin red'));
      await expectLater(
        fetchOverpass(
          'consulta',
          client: client,
          maximumAttempts: 2,
          sleep: (_) async {},
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('generate_seed_sql', () {
    test('los importados usan UPSERT y respetan needs_review', () {
      final String sql = buildSeedSql(
        <Map<String, Object?>>[
          <String, Object?>{
            ...mapOsmPlace(
              osmPlace(<String, String>{'amenity': 'pub'}, name: "Paddy's"),
            )!,
          },
        ],
        inputPath: 'prueba.json',
      );
      expect(sql, contains("'Paddy''s'"));
      expect(sql, contains('ON CONFLICT (source, source_id)'));
      expect(sql, contains('CASE WHEN places.needs_review'));
      expect(sql, contains('DELETE FROM place_tags'));
      expect(sql, contains("'{}'::jsonb"));
    });

    test('los curados mantienen el INSERT simple', () {
      final String sql = buildSeedSql(
        <Map<String, Object?>>[
          <String, Object?>{
            'id': 'a1',
            'category_slug': 'museo',
            'name': 'Museo',
            'description': '',
            'address': null,
            'latitude': -13.5,
            'longitude': -71.9,
            'price_level': 2,
            'is_outdoor': false,
            'best_time_buckets': <String>['morning'],
            'companion_fit': <String>[],
            'image_urls': <String>[],
            'tag_weights': <String, Object?>{'museo': 1.0},
            'is_active': true,
          },
        ],
        inputPath: 'prueba.json',
      );
      expect(sql, isNot(contains('ON CONFLICT')));
      expect(sql, contains("'{}'::companion_type[]"));
      expect(sql, contains('JOIN tags t ON t.slug = v.slug;'));
    });
  });
}
