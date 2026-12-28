/// Descarga de lugares desde la Overpass API de OpenStreetMap.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Distritos importados: provincia de Cusco (8) y Valle Sagrado (Calca y
/// Urubamba). Las tildes se escriben con `.` porque OSM a veces las omite.
const List<String> importedDistrictPatterns = <String>[
  // Provincia de Cusco
  'Cusco', 'Ccorca', 'Poroy', 'San Jer.nimo', 'San Sebasti.n', 'Santiago',
  'Saylla', 'Wanchaq',
  // Provincia de Calca
  'Calca', 'Coya', 'Lamay', 'P.sac', 'Taray', 'San Salvador',
  // Provincia de Urubamba
  'Urubamba', 'Chinchero', 'Huayllabamba', 'Machupicchu', 'Maras',
  'Ollantaytambo', 'Yucay',
];

/// Consulta Overpass QL: busca los distritos dentro del departamento de
/// Cusco (evita homónimos de otras regiones) y, por cada uno, emite el área
/// y luego sus lugares con nombre.
String buildDistrictsQuery({int timeoutInSeconds = 300}) {
  final String districtRegex =
      '^(Distrito de )?(${importedDistrictPatterns.join('|')})\$';
  return '''
[out:json][timeout:$timeoutInSeconds];
area["name"="Cusco"]["boundary"="administrative"]["admin_level"="4"]->.dep;
rel(area.dep)["boundary"="administrative"]["admin_level"="8"]["name"~"$districtRegex"];
map_to_area->.districts;
foreach.districts->.d(
  .d out tags;
  (
    nwr["name"]["tourism"~"^(museum|attraction|viewpoint|gallery)\$"](area.d);
    nwr["name"]["historic"~"^(archaeological_site|monument|ruins|church|building)\$"](area.d);
    nwr["name"]["amenity"~"^(restaurant|cafe|bar|pub|nightclub|fast_food|ice_cream|marketplace)\$"](area.d);
    nwr["name"]["leisure"~"^(park|garden)\$"](area.d);
    nwr["name"]["shop"~"^(craft|art|souvenir)\$"](area.d);
  );
  out center tags qt;
);
''';
}

/// Servidores públicos; si uno está saturado se prueba el siguiente.
const List<String> overpassEndpoints = <String>[
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
  'https://overpass.private.coffee/api/interpreter',
];

/// Envía [query] con espera exponencial (2 s, 4 s, 8 s…) y rotando servidores.
Future<Map<String, Object?>> fetchOverpass(
  String query, {
  http.Client? client,
  int maximumAttempts = 6,
  Duration initialBackoff = const Duration(seconds: 2),
  Future<void> Function(Duration) sleep = Future<void>.delayed,
}) async {
  final http.Client httpClient = client ?? http.Client();
  Duration backoff = initialBackoff;
  Object? lastError;
  try {
    for (int attempt = 0; attempt < maximumAttempts; attempt++) {
      final String endpoint =
          overpassEndpoints[attempt % overpassEndpoints.length];
      try {
        final http.Response response = await httpClient.post(
          Uri.parse(endpoint),
          headers: <String, String>{
            'User-Agent': 'VibeTrip-importer/1.0 (proyecto universitario)',
          },
          body: <String, String>{'data': query},
        ).timeout(const Duration(minutes: 6));
        if (response.statusCode == 200) {
          return jsonDecode(utf8.decode(response.bodyBytes))
              as Map<String, Object?>;
        }
        lastError = 'HTTP ${response.statusCode} en $endpoint';
      } on Exception catch (error) {
        lastError = '$error en $endpoint';
      }
      stderr.writeln('Intento ${attempt + 1} falló ($lastError); '
          'reintento en ${backoff.inSeconds} s.');
      await sleep(backoff);
      backoff *= 2;
    }
  } finally {
    if (client == null) httpClient.close();
  }
  throw HttpException('Overpass no respondió: $lastError');
}
