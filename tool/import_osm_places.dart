// Importa lugares de OpenStreetMap (Overpass API) a assets/seed/places_osm.json.
//
// Uso:
//   dart run tool/import_osm_places.dart
//   dart run tool/import_osm_places.dart --from-file respuesta_overpass.json
//   dart run tool/import_osm_places.dart --save-raw respuesta_overpass.json
//
// Después: dart run tool/generate_seed_sql.dart --input assets/seed/places_osm.json
//              --output supabase/seed_places_osm.sql
//
// Datos © OpenStreetMap contributors, licencia ODbL (E8 §8.2).
import 'dart:convert';
import 'dart:io';

import 'osm/osm_place.dart';
import 'osm/osm_place_mapper.dart';
import 'osm/overpass_client.dart';
import 'osm/place_deduplicator.dart';

const String curatedSeedPath = 'assets/seed/places.json';
const String outputPath = 'assets/seed/places_osm.json';

Future<void> main(List<String> arguments) async {
  final String? fromFile = _option(arguments, '--from-file');
  final String? saveRaw = _option(arguments, '--save-raw');

  final Map<String, Object?> response;
  if (fromFile != null) {
    response =
        jsonDecode(File(fromFile).readAsStringSync()) as Map<String, Object?>;
  } else {
    stdout.writeln('Consultando Overpass (puede tardar varios minutos)…');
    response = await fetchOverpass(buildDistrictsQuery());
    if (saveRaw != null) {
      File(saveRaw).writeAsStringSync(jsonEncode(response));
    }
  }

  final List<OsmPlace> osmPlaces = parseOverpassResponse(response);
  final List<PlaceRow> mapped =
      osmPlaces.map(mapOsmPlace).whereType<PlaceRow>().toList();

  final List<PlaceRow> curated = ((jsonDecode(
    File(curatedSeedPath).readAsStringSync(),
  ) as Map<String, Object?>)['places']! as List<Object?>)
      .cast<PlaceRow>();

  final DeduplicationResult result = deduplicatePlaces(
    importedPlaces: mapped,
    curatedPlaces: curated,
  );

  final Map<String, Object?> document = <String, Object?>{
    'version': 1,
    'city': 'Cusco, Perú (provincias de Cusco, Calca y Urubamba)',
    'source': 'OpenStreetMap vía Overpass API',
    'license': 'ODbL 1.0 — © OpenStreetMap contributors',
    'notes': 'ARCHIVO GENERADO por tool/import_osm_places.dart. Pesos y '
        'precios asignados por reglas (needs_review = true).',
    'places': result.places,
  };
  File(outputPath).writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(document)}\n',
  );

  final Map<String, int> byDistrict = <String, int>{};
  final Map<String, int> byCategory = <String, int>{};
  for (final PlaceRow place in result.places) {
    byDistrict.update(
      place['district']! as String,
      (n) => n + 1,
      ifAbsent: () => 1,
    );
    byCategory.update(
      place['category_slug']! as String,
      (n) => n + 1,
      ifAbsent: () => 1,
    );
  }
  stdout
    ..writeln('Elementos OSM: ${osmPlaces.length}')
    ..writeln('Sin categoría VibeTrip: ${osmPlaces.length - mapped.length}')
    ..writeln('Duplicados de lugares curados: '
        '${result.droppedAsCuratedDuplicates}')
    ..writeln('Duplicados entre importados: '
        '${result.droppedAsImportedDuplicates}')
    ..writeln('Lugares escritos en $outputPath: ${result.places.length}')
    ..writeln('Por distrito: ${_sorted(byDistrict)}')
    ..writeln('Por categoría: ${_sorted(byCategory)}');
}

String? _option(List<String> arguments, String name) {
  final int index = arguments.indexOf(name);
  return index >= 0 && index + 1 < arguments.length
      ? arguments[index + 1]
      : null;
}

String _sorted(Map<String, int> counts) {
  final List<MapEntry<String, int>> entries = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return entries.map((entry) => '${entry.key} ${entry.value}').join(', ');
}
