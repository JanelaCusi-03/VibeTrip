import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/auth_providers.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/places/presentation/map_screen.dart';
import '../../features/places/presentation/place_detail_screen.dart';
import '../../features/profile/presentation/home_gate.dart';
import '../../features/profile/presentation/profile_screen.dart';
import 'app_routes.dart';

/// Rutas de la app. Si hace falta iniciar sesión (E7) toda ruta redirige a
/// `/login`; al iniciar sesión o elegir el modo invitado se vuelve a `/`.
final Provider<GoRouter> appRouterProvider = Provider<GoRouter>((ref) {
  // El router no se recrea: se le avisa que vuelva a evaluar la redirección.
  final ValueNotifier<bool> needsLogin =
      ValueNotifier<bool>(ref.read(needsLoginProvider));
  ref
    ..listen<bool>(needsLoginProvider, (_, next) => needsLogin.value = next)
    ..onDispose(needsLogin.dispose);

  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.home,
    refreshListenable: needsLogin,
    redirect: (context, state) {
      final bool isOnLogin = state.matchedLocation == AppRoutes.login;
      if (needsLogin.value) return isOnLogin ? null : AppRoutes.login;
      return isOnLogin ? AppRoutes.home : null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const HomeGate(),
      ),
      GoRoute(
        path: AppRoutes.placeDetailPattern,
        builder: (context, state) =>
            PlaceDetailScreen(placeId: state.pathParameters['placeId']!),
      ),
      GoRoute(
        path: AppRoutes.map,
        builder: (context, state) => const MapScreen(),
      ),
      GoRoute(
        path: AppRoutes.profile,
        builder: (context, state) => const ProfileScreen(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
