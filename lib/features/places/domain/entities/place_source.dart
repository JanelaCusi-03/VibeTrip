/// Origen de los datos de un lugar (ENUM `place_source`, Entregable 8).
enum PlaceSource {
  /// Curado por el equipo (`assets/seed/places.json`).
  manual('manual', 'Equipo VibeTrip'),

  /// Importado de OpenStreetMap (licencia ODbL).
  osm('osm', '© OpenStreetMap contributors'),

  /// Reservado para Foursquare Open Source Places.
  foursquare('foursquare', 'Foursquare Open Source Places');

  const PlaceSource(this.wireName, this.attribution);

  final String wireName;

  /// Texto de atribución que se muestra junto a los datos.
  final String attribution;

  /// Valores desconocidos o ausentes se tratan como [manual].
  static PlaceSource fromWireName(String? wireName) => values.firstWhere(
        (source) => source.wireName == wireName,
        orElse: () => manual,
      );
}
