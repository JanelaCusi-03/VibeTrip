import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibetrip/core/data/json_reading.dart';
import 'package:vibetrip/core/domain/geo_distance.dart';
import 'package:vibetrip/core/domain/tag_catalog.dart';
import 'package:vibetrip/features/places/data/datasources/place_local_cache_data_source.dart';
import 'package:vibetrip/features/places/data/datasources/place_remote_data_source.dart';
import 'package:vibetrip/features/places/data/models/place_json_mapper.dart';
import 'package:vibetrip/features/places/data/repositories/cached_place_repository.dart';
import 'package:vibetrip/features/places/data/repositories/remote_place_repository.dart';
import 'package:vibetrip/features/places/domain/entities/place.dart';
import 'package:vibetrip/features/places/domain/entities/place_category.dart';
import 'package:vibetrip/features/places/domain/entities/place_source.dart';
import 'package:vibetrip/features/places/domain/entities/search_area.dart';
import 'package:vibetrip/features/places/domain/repositories/place_repository.dart';
import 'package:vibetrip/features/places/domain/services/grid_clusterer.dart';

import '../../helpers/fixtures.dart';

class MockPlaceRepository extends Mock implements PlaceRepository {}

Future<String> loadCuratedSeed() =>
    File(SeedPlaceDataSource.assetPath).readAsString();

Future<String> loadImportedSeed() =>
    File(SeedPlaceDataSource.importedAssetPath).readAsString();

const GeoPoint sanBlas = GeoPoint(latitude: -13.5145, longitude: -71.9757);
const GeoPoint sanJeronimo = GeoPoint(latitude: -13.5440, longitude: -71.8870);

void main() {
  setUpAll(() {
    registerFallbackValue(
      const SearchArea(center: plazaDeArmas, radiusInMeters: 1000),
    );
  });

  group('Lugares importados de OpenStreetMap (assets/seed/places_osm.json)',
      () {
    late List<Place> imported;
    late List<Place> curated;

    setUpAll(() async {
      imported = (jsonDecode(await loadImportedSeed()) as JsonMap)
          .read<List<Object?>>('places')
          .cast<JsonMap>()
          .map(PlaceJsonMapper.fromJson)
          .toList();
      curated = await const RemotePlaceRepository(
        SeedPlaceDataSource(loadCuratedSeed),
      ).getActivePlaces();
    });

    test('tiene al menos 300 lugares con ids únicos (RF-18)', () {
      expect(imported.length, greaterThanOrEqualTo(300));
      final Set<String> ids = <String>{
        for (final Place place in <Place>[...imported, ...curated]) place.id,
      };
      expect(ids, hasLength(imported.length + curated.length));
    });

    test('cada lugar viene de OSM con source_id, distrito y revisión pendiente',
        () {
      for (final Place place in imported) {
        expect(place.source, PlaceSource.osm, reason: place.name);
        expect(
          place.sourceId,
          matches(RegExp(r'^(node|way|relation)/\d+$')),
          reason: place.name,
        );
        expect(place.district, isNotNull, reason: place.name);
        expect(place.needsReview, isTrue, reason: place.name);
        expect(
          place.sourceUrl.toString(),
          startsWith('https://www.openstreetmap.org/'),
        );
      }
    });

    test('incluye los 8 distritos de la provincia de Cusco', () {
      final Set<String?> districts =
          imported.map((place) => place.district).toSet();
      expect(
        districts,
        containsAll(<String>[
          'Cusco',
          'Wanchaq',
          'San Sebastián',
          'Santiago',
          'San Jerónimo',
          'Saylla',
          'Poroy',
          'Ccorca',
        ]),
      );
    });

    test('vectores válidos y coordenadas dentro del departamento de Cusco', () {
      for (final Place place in imported) {
        expect(place.tagVector.isZero, isFalse, reason: place.name);
        expect(
          place.tagVector.components,
          everyElement(inInclusiveRange(0, 1)),
          reason: place.name,
        );
        expect(place.location.latitude, inInclusiveRange(-15.5, -11.0));
        expect(place.location.longitude, inInclusiveRange(-74.0, -70.0));
        expect(place.bestTimeBuckets, isNotEmpty, reason: place.name);
      }
      // Todas las etiquetas usadas existen en el catálogo de 48.
      final JsonMap document = jsonDecode(
        File(SeedPlaceDataSource.importedAssetPath).readAsStringSync(),
      ) as JsonMap;
      for (final JsonMap row
          in document.read<List<Object?>>('places').cast<JsonMap>()) {
        for (final String slug in row.readWeightMap('tag_weights').keys) {
          expect(TagCatalog.contains(slug), isTrue, reason: slug);
        }
      }
    });
  });

  group('SearchArea', () {
    test('contains usa Haversine', () {
      const SearchArea area =
          SearchArea(center: plazaDeArmas, radiusInMeters: 1000);
      expect(area.contains(sanBlas), isTrue);
      expect(area.contains(sanJeronimo), isFalse);
    });

    test('la clave de caché agrupa centros a menos de ~1 km', () {
      const SearchArea a = SearchArea(
        center: GeoPoint(latitude: -13.5167, longitude: -71.9788),
        radiusInMeters: 3000,
      );
      const SearchArea b = SearchArea(
        center: GeoPoint(latitude: -13.5170, longitude: -71.9790),
        radiusInMeters: 3000,
      );
      const SearchArea otherRadius = SearchArea(
        center: GeoPoint(latitude: -13.5167, longitude: -71.9788),
        radiusInMeters: 5000,
      );
      expect(a.cacheKey, b.cacheKey);
      expect(a.cacheKey, isNot(otherRadius.cacheKey));
      expect(a, isNot(b));
      expect(
        a,
        const SearchArea(
          center: GeoPoint(latitude: -13.5167, longitude: -71.9788),
          radiusInMeters: 3000,
        ),
      );
      expect(a.hashCode, isNot(otherRadius.hashCode));
      expect(a.toString(), contains('3000m'));
    });
  });

  group('PlaceSource y Place', () {
    test('fromWireName con valores desconocidos devuelve manual', () {
      expect(PlaceSource.fromWireName('osm'), PlaceSource.osm);
      expect(PlaceSource.fromWireName('foursquare'), PlaceSource.foursquare);
      expect(PlaceSource.fromWireName(null), PlaceSource.manual);
      expect(PlaceSource.fromWireName('otro'), PlaceSource.manual);
      expect(PlaceSource.osm.attribution, contains('OpenStreetMap'));
    });

    test('sourceUrl solo existe para lugares de OSM', () {
      expect(buildPlace().sourceUrl, isNull);
      final Place osm = PlaceJsonMapper.fromJson(<String, Object?>{
        ...PlaceJsonMapper.toJson(buildPlace()),
        'source': 'osm',
        'source_id': 'node/99',
        'district': 'Wanchaq',
        'needs_review': true,
      });
      expect(osm.sourceUrl, Uri.parse('https://www.openstreetmap.org/node/99'));
      expect(osm.district, 'Wanchaq');

      final JsonMap roundTrip = PlaceJsonMapper.toJson(osm);
      expect(roundTrip['source'], 'osm');
      expect(roundTrip['source_id'], 'node/99');
      expect(roundTrip['needs_review'], isTrue);
    });

    test('las categorías nuevas existen con su categoría raíz', () {
      expect(
        PlaceCategoryCatalog.rootOf(PlaceCategoryCatalog.bySlug('mercado'))
            .slug,
        'gastronomia',
      );
      expect(
        PlaceCategoryCatalog.rootOf(PlaceCategoryCatalog.bySlug('artesania'))
            .slug,
        'turismo_cultura',
      );
    });
  });

  group('GridClusterer', () {
    final List<Place> places = <Place>[
      buildPlace(id: 'a', location: plazaDeArmas),
      buildPlace(
        id: 'b',
        location: const GeoPoint(latitude: -13.5168, longitude: -71.9789),
      ),
      buildPlace(id: 'c', location: sanJeronimo),
    ];

    test('con zoom lejano agrupa los cercanos', () {
      final List<PlaceCluster> clusters =
          const GridClusterer().cluster(places, zoom: 12);
      expect(clusters, hasLength(2));
      final PlaceCluster center =
          clusters.firstWhere((cluster) => cluster.size == 2);
      expect(center.isSingle, isFalse);
      expect(center.center.latitude, closeTo(-13.51675, 1e-6));
    });

    test('desde el zoom máximo muestra cada lugar', () {
      final List<PlaceCluster> clusters =
          const GridClusterer().cluster(places, zoom: 17);
      expect(clusters, hasLength(3));
      expect(clusters.every((cluster) => cluster.isSingle), isTrue);
    });

    test('la celda se reduce a la mitad por cada nivel de zoom', () {
      const GridClusterer clusterer = GridClusterer();
      expect(
        clusterer.cellSizeInDegrees(14),
        closeTo(clusterer.cellSizeInDegrees(13) / 2, 1e-12),
      );
    });
  });

  group('SeedPlaceDataSource con zona', () {
    const SeedPlaceDataSource dataSource = SeedPlaceDataSource(
      loadCuratedSeed,
      loadImportedJson: loadImportedSeed,
    );

    test('filtra por radio, ordena por cercanía y aplica el tope', () async {
      const SearchArea area =
          SearchArea(center: plazaDeArmas, radiusInMeters: 1500);
      final List<JsonMap> rows =
          await dataSource.fetchActivePlaceRows(area: area);

      expect(rows, isNotEmpty);
      expect(rows.length, lessThanOrEqualTo(SearchArea.maximumCandidates));
      double previous = 0;
      for (final JsonMap row in rows) {
        final double distance = computeHaversineDistanceInMeters(
          plazaDeArmas,
          GeoPoint(
            latitude: row.readDouble('latitude'),
            longitude: row.readDouble('longitude'),
          ),
        );
        expect(distance, lessThanOrEqualTo(1500));
        expect(distance, greaterThanOrEqualTo(previous));
        previous = distance;
      }
    });

    test('San Jerónimo tiene lugares propios', () async {
      final List<JsonMap> rows = await dataSource.fetchActivePlaceRows(
        area: const SearchArea(center: sanJeronimo, radiusInMeters: 2000),
      );
      expect(rows.map((row) => row['district']), contains('San Jerónimo'));
    });

    test('sin zona devuelve curados + importados; por id encuentra ambos',
        () async {
      final List<JsonMap> all = await dataSource.fetchActivePlaceRows();
      expect(all.length, greaterThan(300));
      const RemotePlaceRepository repository =
          RemotePlaceRepository(dataSource);
      final String importedId = all.last['id']! as String;
      expect((await repository.getPlaceById(importedId))?.id, importedId);
      expect(await repository.getPlaceById('no-existe'), isNull);
    });

    test('nearestRowsWithin recorta a 500 candidatos', () {
      final List<JsonMap> rows = <JsonMap>[
        for (int index = 0; index < 600; index++)
          <String, Object?>{
            'id': '$index',
            'latitude': -13.5167 + index * 1e-6,
            'longitude': -71.9788,
          },
      ];
      final List<JsonMap> nearest = nearestRowsWithin(
        rows,
        const SearchArea(center: plazaDeArmas, radiusInMeters: 1000),
      );
      expect(nearest, hasLength(500));
      expect(nearest.first['id'], '0');
    });
  });

  group('CachedPlaceRepository por zona', () {
    late MockPlaceRepository decoratedRepository;
    late PlaceLocalCacheDataSource localCache;
    final DateTime now = DateTime.utc(2026, 11, 28, 12);

    const SearchArea centro =
        SearchArea(center: plazaDeArmas, radiusInMeters: 1000);
    const SearchArea centroCercano = SearchArea(
      center: GeoPoint(latitude: -13.5169, longitude: -71.9790),
      radiusInMeters: 1000,
    );
    const SearchArea jeronimo =
        SearchArea(center: sanJeronimo, radiusInMeters: 1000);

    CachedPlaceRepository buildRepository() => CachedPlaceRepository(
          decoratedRepository: decoratedRepository,
          localCache: localCache,
          clock: () => now,
        );

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      decoratedRepository = MockPlaceRepository();
      localCache = PlaceLocalCacheDataSource(
        await SharedPreferences.getInstance(),
      );
    });

    test('memoriza por celda: moverse unos metros no vuelve a descargar',
        () async {
      when(
        () => decoratedRepository.getActivePlaces(
          forceRefresh: true,
          area: any(named: 'area'),
        ),
      ).thenAnswer((_) async => <Place>[buildPlace()]);
      final CachedPlaceRepository repository = buildRepository();

      await repository.getActivePlaces(area: centro);
      await repository.getActivePlaces(area: centroCercano);
      await repository.getActivePlaces(area: jeronimo);

      verify(
        () => decoratedRepository.getActivePlaces(
          forceRefresh: true,
          area: any(named: 'area'),
        ),
      ).called(2);
    });

    test('sin red filtra la caché en disco a la zona pedida', () async {
      await localCache.savePlaceRows(
        <JsonMap>[
          PlaceJsonMapper.toJson(buildPlace(id: 'centro')),
          PlaceJsonMapper.toJson(
            buildPlace(id: 'jeronimo', location: sanJeronimo),
          ),
        ],
        now.subtract(const Duration(hours: 1)),
      );
      when(
        () => decoratedRepository.getActivePlaces(
          forceRefresh: true,
          area: any(named: 'area'),
        ),
      ).thenThrow(const SocketException('sin red'));
      final CachedPlaceRepository repository = buildRepository();

      final List<Place> places =
          await repository.getActivePlaces(area: jeronimo);

      expect(places.map((place) => place.id), <String>['jeronimo']);
      expect(repository.isServingStaleData, isTrue);
    });

    test('getPlaceById sin red busca en la caché en disco', () async {
      await localCache.savePlaceRows(
        <JsonMap>[PlaceJsonMapper.toJson(buildPlace(id: 'guardado'))],
        now.subtract(const Duration(hours: 1)),
      );
      when(() => decoratedRepository.getPlaceById(any()))
          .thenThrow(const SocketException('sin red'));
      final CachedPlaceRepository repository = buildRepository();

      expect((await repository.getPlaceById('guardado'))?.id, 'guardado');
      expect(await repository.getPlaceById('otro'), isNull);
    });

    test('getPlaceById sin red ni caché lanza PlacesUnavailableException',
        () async {
      when(() => decoratedRepository.getPlaceById(any()))
          .thenThrow(const SocketException('sin red'));

      await expectLater(
        buildRepository().getPlaceById('x'),
        throwsA(isA<PlacesUnavailableException>()),
      );
    });
  });
}
