import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../features/places/data/datasources/place_local_cache_data_source.dart';
import '../../features/places/data/datasources/place_remote_data_source.dart';
import '../../features/places/data/repositories/cached_place_repository.dart';
import '../../features/places/data/repositories/remote_place_repository.dart';
import '../../features/places/domain/repositories/place_repository.dart';
import '../../features/auth/data/local_auth_repository.dart';
import '../../features/auth/data/supabase_auth_repository.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/profile/data/local_user_profile_repository.dart';
import '../../features/profile/data/profile_remote_data_source.dart';
import '../../features/profile/data/synced_user_profile_repository.dart';
import '../../features/profile/domain/repositories/user_profile_repository.dart';
import '../../features/recommendation/data/device_context_sensor.dart';
import '../../features/recommendation/data/open_meteo_weather_source.dart';
import '../../features/recommendation/domain/services/recommendation_context_builder.dart';
import '../../features/recommendation/domain/services/recommendation_engine_service.dart';
import '../../features/telemetry/data/interaction_remote_data_source.dart';
import '../../features/telemetry/data/local_interaction_queue.dart';
import '../../features/telemetry/data/queued_interaction_repository.dart';
import '../../features/telemetry/domain/repositories/interaction_repository.dart';
import '../../features/telemetry/domain/services/telemetry_service.dart';
import '../config/app_config.dart';
import 'core_providers.dart';

/// Composición de dependencias (Dependency Injection con Riverpod).
///
/// Aquí, y solo aquí, se decide qué implementación concreta usa la app:
/// Supabase si está configurado, o el modo local con el seed.

final Provider<Uuid> uuidProvider = Provider<Uuid>((ref) => const Uuid());

/// Un `session_id` nuevo por cada arranque de la app.
final Provider<String> sessionIdProvider =
    Provider<String>((ref) => ref.watch(uuidProvider).v4());

final Provider<PlaceRepository> placeRepositoryProvider =
    Provider<PlaceRepository>((ref) {
  final PlaceRemoteDataSource remoteDataSource = AppConfig.isSupabaseConfigured
      ? SupabasePlaceDataSource(Supabase.instance.client)
      : SeedPlaceDataSource(
          () => rootBundle.loadString(SeedPlaceDataSource.assetPath),
          loadImportedJson: () =>
              rootBundle.loadString(SeedPlaceDataSource.importedAssetPath),
        );
  return CachedPlaceRepository(
    decoratedRepository: RemotePlaceRepository(remoteDataSource),
    localCache: PlaceLocalCacheDataSource(ref.watch(sharedPreferencesProvider)),
    clock: ref.watch(clockProvider),
  );
});

/// Inicio de sesión con Google (E7). Sin Supabase o sin el Client ID web la
/// app funciona solo en modo invitado.
final Provider<AuthRepository> authRepositoryProvider =
    Provider<AuthRepository>((ref) {
  final GoogleIdTokenSource? googleIdTokenSource =
      ref.watch(googleIdTokenSourceProvider);
  return googleIdTokenSource == null
      ? const LocalAuthRepository()
      : SupabaseAuthRepository(
          authClient: Supabase.instance.client.auth,
          googleIdTokenSource: googleIdTokenSource,
        );
});

/// Plugin nativo de Google, compartido por el login (E7) y Calendar (E9):
/// `GoogleSignIn.instance` debe inicializarse una sola vez. `null` si la app
/// no tiene el login configurado.
final Provider<GoogleIdTokenSource?> googleIdTokenSourceProvider =
    Provider<GoogleIdTokenSource?>(
  (ref) => AppConfig.isGoogleSignInConfigured
      ? NativeGoogleIdTokenSource(webClientId: AppConfig.googleWebClientId)
      : null,
);

/// Copia del perfil en el dispositivo (siempre existe).
final Provider<LocalUserProfileRepository> localUserProfileRepositoryProvider =
    Provider<LocalUserProfileRepository>(
  (ref) => LocalUserProfileRepository(ref.watch(sharedPreferencesProvider)),
);

/// Con Supabase, el perfil local se sincroniza con la cuenta (Decorator).
final Provider<UserProfileRepository> userProfileRepositoryProvider =
    Provider<UserProfileRepository>((ref) {
  final LocalUserProfileRepository localRepository =
      ref.watch(localUserProfileRepositoryProvider);
  if (!AppConfig.isSupabaseConfigured) return localRepository;
  return SyncedUserProfileRepository(
    localRepository: localRepository,
    remoteDataSource: SupabaseProfileRemoteDataSource(Supabase.instance.client),
    currentAccountId: () => ref.read(authRepositoryProvider).currentUser?.id,
  );
});

final Provider<InteractionRepository> interactionRepositoryProvider =
    Provider<InteractionRepository>(
  (ref) => QueuedInteractionRepository(
    queue: LocalInteractionQueue(ref.watch(sharedPreferencesProvider)),
    remoteDataSource: AppConfig.isSupabaseConfigured
        ? SupabaseInteractionRemoteDataSource(Supabase.instance.client)
        : const LocalOnlyInteractionRemoteDataSource(),
  ),
);

final Provider<TelemetryService> telemetryServiceProvider =
    Provider<TelemetryService>(
  (ref) => TelemetryService(
    profileRepository: ref.watch(userProfileRepositoryProvider),
    interactionRepository: ref.watch(interactionRepositoryProvider),
    generateEventId: ref.watch(uuidProvider).v4,
    clock: ref.watch(clockProvider),
    sessionId: ref.watch(sessionIdProvider),
  ),
);

final Provider<RecommendationEngineService> recommendationEngineProvider =
    Provider<RecommendationEngineService>(
  (ref) => RecommendationEngineService(),
);

final Provider<ContextSensor> contextSensorProvider = Provider<ContextSensor>(
  (ref) => DeviceContextSensor(
    weatherSource: OpenMeteoWeatherSource(
      httpClient: ref.watch(httpClientProvider),
      clock: ref.watch(clockProvider),
    ),
  ),
);
