import '../domain/entities/app_user.dart';
import '../domain/repositories/auth_repository.dart';

/// Modo local (sin Supabase): no hay cuentas, todos usan la app como invitado.
class LocalAuthRepository implements AuthRepository {
  const LocalAuthRepository();

  @override
  bool get isGoogleSignInAvailable => false;

  @override
  AppUser? get currentUser => null;

  @override
  Stream<AppUser?> authStateChanges() => Stream<AppUser?>.value(null);

  @override
  Future<AppUser> signInWithGoogle() => Future<AppUser>.error(
        const SignInFailedException(
          'El inicio de sesión no está configurado en esta versión de la app.',
        ),
      );

  @override
  Future<void> signOut() async {}
}
