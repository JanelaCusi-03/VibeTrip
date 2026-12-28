import 'dart:async';
import 'package:geolocator/geolocator.dart';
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
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({
    super.key,
    this.destinationLat,
    this.destinationLon,
    this.originLat,
    this.originLon,
    this.destinationName,
  });

  final double? destinationLat, destinationLon, originLat, originLon;
  final String? destinationName;

  static const String tileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String userAgentPackageName = 'pe.edu.unsaac.vibetrip';

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

Future<bool> _locationAllowed() async {
  if (!await Geolocator.isLocationServiceEnabled()) return false;
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  return permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always;
}

class _MapScreenState extends ConsumerState<MapScreen> {
  final MapController _map = MapController();
  StreamSubscription<Position>? _subscription;
  LatLng? _position;
  String? _locationMessage = 'Buscando tu ubicación GPS…';

  @override
  void initState() {
    super.initState();
    _startLocation();
  }

  Future<void> _startLocation() async {
    try {
      if (!await _locationAllowed()) {
        if (mounted) {
          setState(
            () => _locationMessage =
                'Activa la ubicación y permite el acceso al GPS.',
          );
        }
        return;
      }
      if (!mounted) return;
      _subscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen(
        (position) {
          if (!mounted) return;
          final point = LatLng(position.latitude, position.longitude);
          final first = _position == null;
          setState(() {
            _position = point;
            _locationMessage = position.isMocked
                ? 'El dispositivo reporta una ubicación simulada.'
                : null;
          });
          if (first) {
            try {
              _map.move(point, 16);
            } catch (_) {}
          }
        },
        onError: (Object error) {
          if (mounted) {
            setState(() => _locationMessage = 'No se pudo leer el GPS.');
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _locationMessage = 'No se pudo leer el GPS.');
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.destinationLat != null && widget.destinationLon != null) {
      return _DirectionsMap(
        destination: LatLng(widget.destinationLat!, widget.destinationLon!),
        name: widget.destinationName ?? 'Destino',
      );
    }
    final List<Place> places = ref.watch(placesProvider).value ?? <Place>[];
    final UserProfile? profile = ref.watch(userProfileControllerProvider).value;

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
            mapController: _map,
            options: MapOptions(
              initialCenter: _position ?? _toLatLng(manualZoneLocation),
              initialZoom: 14.5,
            ),
            children: <Widget>[
              TileLayer(
                urlTemplate: MapScreen.tileUrlTemplate,
                userAgentPackageName: MapScreen.userAgentPackageName,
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
                  if (_position != null)
                    Marker(
                      point: _position!,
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
          Positioned(
            right: 16,
            bottom: 48,
            child: FloatingActionButton.small(
              heroTag: 'map-location',
              onPressed: () {
                if (_position != null) {
                  _map.move(_position!, 16);
                } else {
                  _subscription?.cancel();
                  _startLocation();
                }
              },
              child: const Icon(Icons.my_location),
            ),
          ),
          if (_locationMessage != null)
            Positioned(
              left: 8,
              right: 64,
              bottom: 48,
              child: Material(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(_locationMessage!),
                ),
              ),
            ),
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
                context.push(AppRoutes.placeDetail(place.id), extra: place);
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

// Rutas estimadas mediante los servicios públicos de OSRM.
class _DirectionsMap extends StatefulWidget {
  const _DirectionsMap({required this.destination, required this.name});
  final LatLng destination;
  final String name;
  @override
  State<_DirectionsMap> createState() => _DirectionsMapState();
}

class _DirectionsMapState extends State<_DirectionsMap> {
  final MapController navigationMap = MapController();
  bool navigating = false;
  List<Map<String, dynamic>> steps = [];
  int stepIndex = 0;
  LatLng? routeOrigin;
  LatLng? origin;
  List<LatLng> points = [];
  bool driving = false;
  String status = 'Buscando tu ubicación GPS…';
  StreamSubscription<Position>? subscription;
  int request = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      if (!await _locationAllowed()) {
        if (mounted) {
          setState(
            () => status = 'Activa la ubicación y permite el acceso al GPS.',
          );
        }
        return;
      }
      if (!mounted) return;
      subscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 30,
        ),
      ).listen(
        (position) {
          if (!mounted) return;
          final current = LatLng(position.latitude, position.longitude);
          setState(() => origin = current);
          if (navigating) {
            navigationMap.move(current, 17);
            while (stepIndex < steps.length &&
                _distanceToStep(current, steps[stepIndex]) < 30) {
              stepIndex++;
            }
            if (Geolocator.distanceBetween(
                  current.latitude,
                  current.longitude,
                  widget.destination.latitude,
                  widget.destination.longitude,
                ) <
                25) {
              setState(() {
                navigating = false;
                status = 'Has llegado al destino.';
              });
              return;
            }
            final nearRoute = points.any(
              (p) =>
                  Geolocator.distanceBetween(
                    current.latitude,
                    current.longitude,
                    p.latitude,
                    p.longitude,
                  ) <
                  80,
            );
            if (!nearRoute &&
                (routeOrigin == null ||
                    Geolocator.distanceBetween(
                          current.latitude,
                          current.longitude,
                          routeOrigin!.latitude,
                          routeOrigin!.longitude,
                        ) >
                        60)) {
              _loadRoute();
            }
          } else if (routeOrigin == null) {
            _loadRoute();
          }
        },
        onError: (Object error) {
          if (mounted) setState(() => status = 'No se pudo leer el GPS.');
        },
      );
    } catch (_) {
      if (mounted) setState(() => status = 'No se pudo leer el GPS.');
    }
  }

  Future<void> _loadRoute() async {
    final a = origin;
    if (a == null) return;
    final id = ++request;
    final car = driving;
    setState(() {
      points = [];
      status = 'Calculando ruta…';
    });
    try {
      final b = widget.destination;
      final host = car ? 'routed-car' : 'routed-foot';
      final uri =
          Uri.parse('https://routing.openstreetmap.de/$host/route/v1/driving/'
                  '${a.longitude},${a.latitude};${b.longitude},${b.latitude}')
              .replace(
        queryParameters: {
          'overview': 'full',
          'geometries': 'geojson',
          'steps': 'true',
        },
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw StateError('Ruta no disponible');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final route = (data['routes'] as List).first as Map<String, dynamic>;
      final coordinates =
          (route['geometry'] as Map<String, dynamic>)['coordinates'] as List;
      final line = [
        for (final dynamic pair in coordinates)
          LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble()),
      ];
      if (!mounted || id != request) return;
      setState(() {
        points = line;
        routeOrigin = a;
        steps = [
          for (final leg in route['legs'] as List)
            for (final step in leg['steps'] as List)
              Map<String, dynamic>.from(step as Map),
        ];
        stepIndex = 0;
        status =
            '${((route['distance'] as num) / 1000).toStringAsFixed(1)} km · '
            '${((route['duration'] as num) / 60).ceil()} min aprox.';
      });
    } catch (_) {
      if (mounted && id == request) {
        setState(
          () => status = 'Ruta no disponible. Revisa tu conexión y reintenta.',
        );
      }
    }
  }

  double _distanceToStep(LatLng current, Map<String, dynamic> step) {
    final location = (step['maneuver'] as Map)['location'] as List;
    return Geolocator.distanceBetween(
      current.latitude,
      current.longitude,
      (location[1] as num).toDouble(),
      (location[0] as num).toDouble(),
    );
  }

  String _instruction(Map<String, dynamic> step) {
    final maneuver = step['maneuver'] as Map;
    final type = maneuver['type'];
    final modifier = maneuver['modifier'];
    final road = (step['name'] as String?) ?? '';
    final direction = switch (modifier) {
      'left' => 'a la izquierda',
      'right' => 'a la derecha',
      'slight left' => 'ligeramente a la izquierda',
      'slight right' => 'ligeramente a la derecha',
      'sharp left' => 'cerrado a la izquierda',
      'sharp right' => 'cerrado a la derecha',
      'uturn' => 'en U',
      _ => 'recto',
    };
    final action = switch (type) {
      'depart' => 'Sal del punto de partida',
      'arrive' => 'Llegada al destino',
      'roundabout' || 'rotary' => 'Entra en la rotonda',
      'turn' => 'Gira $direction',
      'merge' => 'Incorpórate $direction',
      _ => 'Continúa $direction',
    };
    return road.isEmpty ? action : '$action · $road';
  }

  @override
  void dispose() {
    subscription?.cancel();
    navigationMap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = origin;
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              key: ValueKey(start == null ? 'waiting' : 'located'),
              mapController: navigationMap,
              options: MapOptions(
                initialCenter: widget.destination,
                initialZoom: 15,
                initialCameraFit: start == null
                    ? null
                    : CameraFit.bounds(
                        bounds: LatLngBounds.fromPoints(
                          [start, widget.destination],
                        ),
                        padding: const EdgeInsets.all(48),
                        maxZoom: 16,
                      ),
              ),
              children: [
                TileLayer(
                  urlTemplate: MapScreen.tileUrlTemplate,
                  userAgentPackageName: MapScreen.userAgentPackageName,
                ),
                if (points.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: points,
                        strokeWidth: 7,
                        color: Colors.blue,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (start != null)
                      Marker(point: start, child: const _UserLocationDot()),
                    Marker(
                      point: widget.destination,
                      child: const Icon(
                        Icons.location_on,
                        color: Colors.red,
                        size: 38,
                      ),
                    ),
                  ],
                ),
                const RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.directions_walk),
                        label: Text('A pie'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.directions_car),
                        label: Text('Auto'),
                      ),
                    ],
                    selected: {driving},
                    onSelectionChanged: (value) {
                      setState(() => driving = value.first);
                      _loadRoute();
                    },
                  ),
                  Text('Desde tu GPS hasta ${widget.name}'),
                  Text(status),
                  if (navigating && start != null && stepIndex < steps.length)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '${_distanceToStep(start, steps[stepIndex]).round()} m · ${_instruction(steps[stepIndex])}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  TextButton(
                    onPressed: () {
                      if (origin != null) {
                        _loadRoute();
                      } else {
                        subscription?.cancel();
                        _start();
                      }
                    },
                    child: const Text('Actualizar'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
