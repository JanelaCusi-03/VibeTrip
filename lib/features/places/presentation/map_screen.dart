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
import '../../recommendation/presentation/feed_providers.dart';
import '../domain/entities/place.dart';
import '../domain/entities/place_category.dart';
import '../domain/services/grid_clusterer.dart';

/// Mapa interactivo con pines personalizados por categoría (RF-13).
///
/// Con cientos de lugares los pines cercanos se agrupan en burbujas con el
/// número de lugares; al tocar una burbuja el mapa se acerca (E8).
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  static const String tileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String userAgentPackageName = 'pe.edu.unsaac.vibetrip';
  static const double initialZoom = 14.5;

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  static const GridClusterer _clusterer = GridClusterer();

  final MapController _mapController = MapController();

  /// Zoom redondeado a medios niveles: evita reagrupar en cada cuadro.
  double _clusteringZoom = MapScreen.initialZoom;

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    final double roundedZoom = (camera.zoom * 2).roundToDouble() / 2;
    if (roundedZoom != _clusteringZoom) {
      setState(() => _clusteringZoom = roundedZoom);
    }
  }

  void _zoomInto(PlaceCluster cluster) => _mapController.move(
        _toLatLng(cluster.center),
        _mapController.camera.zoom + 2,
      );

  @override
  Widget build(BuildContext context) {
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
    final List<PlaceCluster> clusters =
        _clusterer.cluster(visiblePlaces, zoom: _clusteringZoom);

    return Scaffold(
      appBar: AppBar(title: const Text('Mapa')),
      body: Stack(
        children: <Widget>[
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _toLatLng(userLocation),
              initialZoom: MapScreen.initialZoom,
              onPositionChanged: _onPositionChanged,
            ),
            children: <Widget>[
              TileLayer(
                urlTemplate: MapScreen.tileUrlTemplate,
                userAgentPackageName: MapScreen.userAgentPackageName,
              ),
              MarkerLayer(
                markers: <Marker>[
                  for (final PlaceCluster cluster in clusters)
                    if (cluster.isSingle)
                      Marker(
                        point: _toLatLng(cluster.places.single.location),
                        width: 48,
                        height: 48,
                        child: _CategoryPin(
                          place: cluster.places.single,
                          onTap: () => _showPlaceSheet(
                            context,
                            cluster.places.single,
                            resultsByPlaceId[cluster.places.single.id],
                          ),
                        ),
                      )
                    else
                      Marker(
                        point: _toLatLng(cluster.center),
                        width: 52,
                        height: 52,
                        child: _ClusterBubble(
                          size: cluster.size,
                          onTap: () => _zoomInto(cluster),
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

class _ClusterBubble extends StatelessWidget {
  const _ClusterBubble({required this.size, required this.onTap});

  final int size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '$size lugares; toca para acercar',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.primary,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const <BoxShadow>[
              BoxShadow(blurRadius: 4, color: Colors.black26),
            ],
          ),
          child: Text(
            size > 99 ? '99+' : '$size',
            style: TextStyle(
              color: colors.onPrimary,
              fontWeight: FontWeight.bold,
            ),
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
