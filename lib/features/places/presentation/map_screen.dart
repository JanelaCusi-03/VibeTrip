import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/domain/geo_distance.dart';
import '../../../core/presentation/category_style.dart';
import '../../../core/router/app_routes.dart';
import '../../profile/domain/entities/user_profile.dart';
import '../../profile/presentation/user_profile_controller.dart';
import '../../recommendation/domain/entities/recommendation_result.dart';
import 'package:vibetrip/features/recommendation/presentation/feed_providers.dart';
import '../domain/entities/place.dart';
import '../domain/entities/place_category.dart';

/// Mapa interactivo con pines personalizados por categoría (RF-13).
class MapScreen extends ConsumerWidget {
  const MapScreen(
      {super.key,
      this.destinationLat,
      this.destinationLon,
      this.originLat,
      this.originLon,
      this.destinationName});

  final double? destinationLat, destinationLon, originLat, originLon;
  final String? destinationName;

  static const String tileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String userAgentPackageName = 'pe.edu.unsaac.vibetrip';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (destinationLat != null &&
        destinationLon != null &&
        originLat != null &&
        originLon != null) {
      return _DirectionsMap(
        origin: LatLng(originLat!, originLon!),
        destination: LatLng(destinationLat!, destinationLon!),
        name: destinationName ?? 'Destino',
      );
    }
    final List<Place> places = ref.watch(placesProvider).value ?? <Place>[];
    final UserProfile? profile = ref.watch(userProfileControllerProvider).value;
    final GeoPoint userLocation =
        ref.watch(feedContextProvider).value?.context.userLocation ??
            manualZoneLocation;
    final Map<String, RecommendationResult> resultsByPlaceId =
        <String, RecommendationResult>{
      for (final RecommendationResult result
          in ref.watch(feedProvider).value ?? <RecommendationResult>[])
        result.place.id: result,
    };
    final List<Place> visiblePlaces = places
        .where((place) => !(profile?.isDiscarded(place.id) ?? false))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Mapa')),
      body: Stack(
        children: <Widget>[
          FlutterMap(
            options: MapOptions(
              initialCenter: _toLatLng(userLocation),
              initialZoom: 14.5,
            ),
            children: <Widget>[
              TileLayer(
                urlTemplate: tileUrlTemplate,
                userAgentPackageName: userAgentPackageName,
              ),
              MarkerLayer(
                markers: <Marker>[
                  for (final Place place in visiblePlaces)
                    Marker(
                      point: _toLatLng(place.location),
                      width: 48,
                      height: 48,
                      child: _CategoryPin(
                        place: place,
                        onTap: () => _showPlaceSheet(
                          context,
                          place,
                          resultsByPlaceId[place.id],
                        ),
                      ),
                    ),
                  // Al final para que el punto quede encima de los pines.
                  Marker(
                    point: _toLatLng(userLocation),
                    width: 28,
                    height: 28,
                    child: const _UserLocationDot(),
                  ),
                ],
              ),
              const RichAttributionWidget(
                attributions: <SourceAttribution>[
                  TextSourceAttribution('OpenStreetMap contributors'),
                ],
              ),
            ],
          ),
          const Positioned(left: 8, right: 8, top: 8, child: _CategoryLegend()),
        ],
      ),
    );
  }

  static LatLng _toLatLng(GeoPoint point) =>
      LatLng(point.latitude, point.longitude);

  void _showPlaceSheet(
    BuildContext context,
    Place place,
    RecommendationResult? result,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              place.name,
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(place.category.name),
            if (result != null) ...<Widget>[
              const SizedBox(height: 8),
              Text('${result.matchScore} % match · ${result.explanation}'),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                Navigator.of(sheetContext).pop();
                context.push(AppRoutes.placeDetail(place.id));
              },
              child: const Text('Ver detalle'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryPin extends StatelessWidget {
  const _CategoryPin({required this.place, required this.onTap});

  final Place place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${place.name}, ${place.category.name}',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: CategoryStyle.colorOf(place.category),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const <BoxShadow>[
              BoxShadow(blurRadius: 4, color: Colors.black26),
            ],
          ),
          child: Icon(
            CategoryStyle.iconOf(place.category),
            color: Colors.white,
            size: 22,
          ),
        ),
      ),
    );
  }
}

class _UserLocationDot extends StatelessWidget {
  const _UserLocationDot();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Tu ubicación',
      child: Container(
        decoration: BoxDecoration(
          color: Colors.blue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
        ),
      ),
    );
  }
}

class _CategoryLegend extends StatelessWidget {
  const _CategoryLegend();

  @override
  Widget build(BuildContext context) {
    final List<PlaceCategory> rootCategories =
        PlaceCategoryCatalog.all.where((category) => category.isRoot).toList();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        for (final PlaceCategory category in rootCategories)
          Chip(
            avatar: Icon(
              CategoryStyle.iconOf(category),
              color: CategoryStyle.colorOf(category),
              size: 18,
            ),
            label: Text(category.name),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

// Ruta peatonal de OpenStreetMap mediante el servicio público OSRM.
class _DirectionsMap extends StatefulWidget {
  const _DirectionsMap(
      {required this.origin, required this.destination, required this.name});
  final LatLng origin, destination;
  final String name;
  @override
  State<_DirectionsMap> createState() => _DirectionsMapState();
}

class _DirectionsMapState extends State<_DirectionsMap> {
  List<LatLng> points = <LatLng>[];
  String status = 'Buscando ruta a pie…';

  @override
  void initState() {
    super.initState();
    _loadRoute();
  }

  Future<void> _loadRoute() async {
    try {
      final a = widget.origin;
      final b = widget.destination;
      final uri = Uri.parse(
              'https://routing.openstreetmap.de/routed-foot/route/v1/driving/'
              '${a.longitude},${a.latitude};${b.longitude},${b.latitude}')
          .replace(queryParameters: <String, String>{
        'overview': 'full',
        'geometries': 'geojson'
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw StateError('Ruta no disponible');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final route = (data['routes'] as List).first as Map<String, dynamic>;
      final coordinates =
          (route['geometry'] as Map<String, dynamic>)['coordinates'] as List;
      final line = <LatLng>[
        for (final dynamic pair in coordinates)
          LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble()),
      ];
      if (!mounted) return;
      setState(() {
        points = line;
        status =
            '${((route['distance'] as num) / 1000).toStringAsFixed(1)} km a pie · '
            '${((route['duration'] as num) / 60).ceil()} min aprox.';
      });
    } catch (_) {
      if (mounted)
        setState(() => status =
            'No se pudo obtener la ruta a pie. Comprueba tu conexión.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bounds =
        LatLngBounds.fromPoints(<LatLng>[widget.origin, widget.destination]);
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: Column(children: <Widget>[
        Expanded(
            child: FlutterMap(
          options: MapOptions(
              initialCameraFit: CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.all(48),
            maxZoom: 16,
          )),
          children: <Widget>[
            TileLayer(
                urlTemplate: MapScreen.tileUrlTemplate,
                userAgentPackageName: MapScreen.userAgentPackageName),
            if (points.isNotEmpty)
              PolylineLayer(polylines: <Polyline>[
                Polyline(points: points, strokeWidth: 5, color: Colors.blue),
              ]),
            MarkerLayer(markers: <Marker>[
              Marker(
                  point: widget.origin,
                  child: const Icon(Icons.my_location, color: Colors.blue)),
              Marker(
                  point: widget.destination,
                  child: const Icon(Icons.location_on, color: Colors.red)),
            ]),
            const RichAttributionWidget(attributions: <SourceAttribution>[
              TextSourceAttribution('OpenStreetMap contributors'),
            ]),
          ],
        )),
        SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(16), child: Text(status))),
      ]),
    );
  }
}
