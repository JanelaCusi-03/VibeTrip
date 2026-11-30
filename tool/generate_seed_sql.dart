// Genera el SQL de seed de lugares a partir de un JSON de assets/seed/.
//
// Uso:
//   dart run tool/generate_seed_sql.dart
//   dart run tool/generate_seed_sql.dart --input assets/seed/places_osm.json \
//                                        --output supabase/seed_places_osm.sql
//
// Así la base de Supabase y el modo local usan exactamente los mismos
// lugares. `place_tags` es la fuente de verdad: el trigger
// trg_place_tags_after_change recalcula `embedding` y `tag_weights`.
//
// Los lugares con `source` y `source_id` (importados de OpenStreetMap) se
// insertan con UPSERT por (source, source_id): reimportar actualiza en lugar
// de duplicar y no pisa las correcciones manuales (needs_review = false).
import 'dart:convert';
import 'dart:io';

const String defaultInputPath = 'assets/seed/places.json';
const String defaultOutputPath = 'supabase/seed_places.sql';

void main(List<String> arguments) {
  final String inputPath = _option(arguments, '--input') ?? defaultInputPath;
  final String outputPath = _option(arguments, '--output') ?? defaultOutputPath;

  final Map<String, Object?> seedDocument =
      jsonDecode(File(inputPath).readAsStringSync()) as Map<String, Object?>;
  final List<Map<String, Object?>> places =
      (seedDocument['places']! as List<Object?>).cast<Map<String, Object?>>();

  File(outputPath).writeAsStringSync(
    buildSeedSql(places, inputPath: inputPath),
  );
  stdout.writeln('Generado $outputPath con ${places.length} lugares.');
}

String buildSeedSql(
  List<Map<String, Object?>> places, {
  required String inputPath,
}) {
  final StringBuffer sql = StringBuffer()
    ..writeln('-- ARCHIVO GENERADO por tool/generate_seed_sql.dart; no editar.')
    ..writeln('-- Fuente: $inputPath (${places.length} lugares).')
    ..writeln('-- Ejecutar después de seed.sql (requiere tags y categories).')
    ..writeln();

  for (final Map<String, Object?> place in places) {
    sql.writeln('-- ${place['name']}');
    if (place['source_id'] == null) {
      _writeCuratedInsert(sql, place);
    } else {
      _writeImportedUpsert(sql, place);
    }
    _writePlaceTags(sql, place);
  }
  return sql.toString();
}

void _writeCuratedInsert(StringBuffer sql, Map<String, Object?> place) {
  sql
    ..writeln(
      'INSERT INTO places (id, category_id, name, description, address, '
      'latitude, longitude, price_level, estimated_cost, is_outdoor, '
      'best_time_buckets, companion_fit, image_urls, is_active)',
    )
    ..writeln(
      'SELECT ${quote(place['id'])}, c.id, ${quote(place['name'])}, '
      '${quote(place['description'])}, ${quote(place['address'])}, '
      '${place['latitude']}, ${place['longitude']}, ${place['price_level']}, '
      '${place['estimated_cost'] ?? 'NULL'}, ${place['is_outdoor']}, '
      '${sqlArray(place['best_time_buckets'], 'time_bucket')}, '
      '${sqlArray(place['companion_fit'], 'companion_type')}, '
      '${sqlArray(place['image_urls'], 'text')}, ${place['is_active']}',
    )
    ..writeln(
      'FROM categories c WHERE c.slug = ${quote(place['category_slug'])};',
    );
}

void _writeImportedUpsert(StringBuffer sql, Map<String, Object?> place) {
  sql
    ..writeln(
      'INSERT INTO places (id, source, source_id, district, needs_review, '
      'category_id, name, description, address, latitude, longitude, '
      'price_level, estimated_cost, is_outdoor, best_time_buckets, '
      'companion_fit, opening_hours, image_urls, is_active, last_synced_at)',
    )
    ..writeln(
      'SELECT ${quote(place['id'])}, ${quote(place['source'])}, '
      '${quote(place['source_id'])}, ${quote(place['district'])}, '
      '${place['needs_review'] ?? true}, c.id, ${quote(place['name'])}, '
      '${quote(place['description'])}, ${quote(place['address'])}, '
      '${place['latitude']}, ${place['longitude']}, ${place['price_level']}, '
      '${place['estimated_cost'] ?? 'NULL'}, ${place['is_outdoor']}, '
      '${sqlArray(place['best_time_buckets'], 'time_bucket')}, '
      '${sqlArray(place['companion_fit'], 'companion_type')}, '
      '${quote(jsonEncode(place['opening_hours'] ?? const <String, Object?>{}))}::jsonb, '
      '${sqlArray(place['image_urls'], 'text')}, ${place['is_active']}, NOW()',
    )
    ..writeln(
      'FROM categories c WHERE c.slug = ${quote(place['category_slug'])}',
    )
    ..writeln(
      'ON CONFLICT (source, source_id) WHERE source_id IS NOT NULL DO UPDATE SET',
    )
    ..writeln(
      '  name = EXCLUDED.name, district = EXCLUDED.district, '
      'address = EXCLUDED.address, latitude = EXCLUDED.latitude, '
      'longitude = EXCLUDED.longitude, opening_hours = EXCLUDED.opening_hours, '
      'is_active = EXCLUDED.is_active, last_synced_at = NOW(),',
    )
    ..writeln(
      '  category_id = CASE WHEN places.needs_review '
      'THEN EXCLUDED.category_id ELSE places.category_id END,',
    )
    ..writeln(
      '  description = CASE WHEN places.needs_review '
      'THEN EXCLUDED.description ELSE places.description END,',
    )
    ..writeln(
      '  price_level = CASE WHEN places.needs_review '
      'THEN EXCLUDED.price_level ELSE places.price_level END;',
    );
}

/// Los pesos solo se reemplazan mientras el lugar siga sin revisar.
void _writePlaceTags(StringBuffer sql, Map<String, Object?> place) {
  final Map<String, Object?> tagWeights =
      place['tag_weights']! as Map<String, Object?>;
  final String tagValues = tagWeights.entries
      .map((entry) => '(${quote(entry.key)}, ${entry.value})')
      .join(', ');
  final bool isImported = place['source_id'] != null;
  final String reviewGuard = isImported
      ? ' AND (SELECT needs_review FROM places WHERE id = ${quote(place['id'])})'
      : '';

  if (isImported) {
    sql.writeln(
      'DELETE FROM place_tags WHERE place_id = ${quote(place['id'])}'
      '$reviewGuard;',
    );
  }
  sql
    ..writeln('INSERT INTO place_tags (place_id, tag_id, weight)')
    ..writeln('SELECT ${quote(place['id'])}, t.id, v.weight')
    ..writeln('FROM (VALUES $tagValues) AS v(slug, weight)');
  if (isImported) {
    sql
      ..writeln('JOIN tags t ON t.slug = v.slug')
      ..writeln('WHERE EXISTS (SELECT 1 FROM places p '
          'WHERE p.id = ${quote(place['id'])} AND p.needs_review)')
      ..writeln('ON CONFLICT (place_id, tag_id) DO NOTHING;');
  } else {
    sql.writeln('JOIN tags t ON t.slug = v.slug;');
  }
  sql.writeln();
}

String? _option(List<String> arguments, String name) {
  final int index = arguments.indexOf(name);
  return index >= 0 && index + 1 < arguments.length
      ? arguments[index + 1]
      : null;
}

String quote(Object? value) =>
    value == null ? 'NULL' : "'${value.toString().replaceAll("'", "''")}'";

String sqlArray(Object? values, String elementType) {
  final List<Object?> items = (values as List<Object?>?) ?? const <Object?>[];
  if (items.isEmpty) return "'{}'::$elementType[]";
  return 'ARRAY[${items.map(quote).join(', ')}]::$elementType[]';
}
