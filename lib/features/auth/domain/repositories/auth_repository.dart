import '../entities/app_user.dart';

/// Contrato de autenticación (RF-01).
///
/// La app funciona igual sin cuenta (modo invitado): este contrato solo
/// agrega una identidad para sincronizar el perfil con Supabase.
abstract interface class AuthRepository {
  /// `false` si la app se compiló sin Supabase o sin `GOOGLE_WEB_CLIENT_ID`:
  /// en ese caso no se muestra la pantalla de inicio de sesión.
  bool get isGoogleSignInAvailable;

  AppUser? get currentUser;

  /// Emite el usuario actual al suscribirse y luego cada cambio de sesión.
  Stream<AppUser?> authStateChanges();

  /// Lanza [SignInCancelledException] si el usuario cierra el selector de
  /// cuentas y [SignInFailedException] ante cualquier otro problema.
  Future<AppUser> signInWithGoogle();

  Future<void> signOut();
}

/// El usuario cerró el selector de cuentas de Google: no es un error.
class SignInCancelledException implements Exception {
  const SignInCancelledException();

  @override
  String toString() => 'SignInCancelledException';
}

/// No se pudo iniciar sesión; [message] se muestra al usuario.
class SignInFailedException implements Exception {
  const SignInFailedException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => 'SignInFailedException: $message ($cause)';
}
