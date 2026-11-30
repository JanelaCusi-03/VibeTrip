import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/core_providers.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../profile/presentation/user_profile_controller.dart';
import '../domain/entities/app_user.dart';
import '../domain/repositories/auth_repository.dart';

/// Usuario con sesión iniciada (`null` = invitado o sin sesión).
final StreamProvider<AppUser?> authUserProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

/// `true` si el usuario eligió «Seguir como invitado» (se recuerda).
final NotifierProvider<GuestModeNotifier, bool> guestModeProvider =
    NotifierProvider<GuestModeNotifier, bool>(GuestModeNotifier.new);

class GuestModeNotifier extends Notifier<bool> {
  static const String storageKey = 'auth.guest_mode';

  SharedPreferences get _preferences => ref.read(sharedPreferencesProvider);

  @override
  bool build() => _preferences.getBool(storageKey) ?? false;

  Future<void> set({required bool isGuest}) async {
    state = isGuest;
    await _preferences.setBool(storageKey, isGuest);
  }
}

/// `true` si hay que mostrar la pantalla de inicio de sesión: el login está
/// disponible, no hay sesión y el usuario no eligió el modo invitado.
final Provider<bool> needsLoginProvider = Provider<bool>((ref) {
  if (!ref.watch(authRepositoryProvider).isGoogleSignInAvailable) return false;
  final AsyncValue<AppUser?> user = ref.watch(authUserProvider);
  if (user.isLoading) return false;
  return user.value == null && !ref.watch(guestModeProvider);
});

/// Casos de uso de la sesión. El estado indica si hay una operación en curso
/// o el último error (para mostrarlo en pantalla).
final NotifierProvider<AuthController, AsyncValue<void>>
    authControllerProvider =
    NotifierProvider<AuthController, AsyncValue<void>>(AuthController.new);

class AuthController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  /// HU-07. Cancelar el selector de cuentas no se trata como error.
  Future<void> signInWithGoogle() async {
    state = const AsyncLoading<void>();
    try {
      await _repository.signInWithGoogle();
      await ref.read(guestModeProvider.notifier).set(isGuest: false);
      state = const AsyncData<void>(null);
    } on SignInCancelledException {
      state = const AsyncData<void>(null);
    } on SignInFailedException catch (error, stackTrace) {
      state = AsyncError<void>(error, stackTrace);
    }
  }

  Future<void> continueAsGuest() =>
      ref.read(guestModeProvider.notifier).set(isGuest: true);

  /// Cierra la sesión y olvida la copia local del perfil y de la cola de
  /// telemetría (sus datos siguen en la cuenta): en un celular compartido el
  /// siguiente usuario no ve los gustos del anterior.
  Future<void> signOut() async {
    state = const AsyncLoading<void>();
    await ref.read(userProfileControllerProvider.notifier).forgetLocalData();
    await _repository.signOut();
    await ref.read(guestModeProvider.notifier).set(isGuest: false);
    state = const AsyncData<void>(null);
  }
}
