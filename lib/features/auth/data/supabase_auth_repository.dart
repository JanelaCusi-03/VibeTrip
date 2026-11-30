import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/entities/app_user.dart';
import '../domain/repositories/auth_repository.dart';

/// Obtiene el *ID token* de Google con el selector nativo de cuentas.
///
/// Se separa de [SupabaseAuthRepository] para poder probar el flujo sin el
/// plugin nativo.
abstract interface class GoogleIdTokenSource {
  /// Lanza [SignInCancelledException] si el usuario cierra el selector.
  Future<String> obtainIdToken();

  /// Token de acceso OAuth con [scopes] (permiso incremental, E9). Solo pide
  /// permiso al usuario si aún no lo dio. Lanza [SignInCancelledException] si
  /// lo rechaza.
  Future<String> obtainAccessToken(List<String> scopes);

  Future<void> signOut();
}

/// Implementación con `google_sign_in` 7 (Credential Manager en Android).
///
/// [webClientId] es el *Client ID* OAuth de tipo **Web** de Google Cloud
/// (`serverClientId`): Google emite el ID token para esa audiencia y Supabase
/// lo valida con el mismo Client ID configurado en el proveedor Google.
class NativeGoogleIdTokenSource implements GoogleIdTokenSource {
  NativeGoogleIdTokenSource({required String webClientId})
      : _webClientId = webClientId;

  final String _webClientId;
  Future<void>? _initialization;

  Future<void> _ensureInitialized() => _initialization ??=
      GoogleSignIn.instance.initialize(serverClientId: _webClientId);

  @override
  Future<String> obtainIdToken() async {
    await _ensureInitialized();
    try {
      final GoogleSignInAccount account =
          await GoogleSignIn.instance.authenticate();
      final String? idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const SignInFailedException('Google no devolvió un ID token.');
      }
      return idToken;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const SignInCancelledException();
      }
      throw SignInFailedException(
        'No se pudo iniciar sesión con Google.',
        cause: error,
      );
    }
  }

  @override
  Future<String> obtainAccessToken(List<String> scopes) async {
    await _ensureInitialized();
    final GoogleSignInAuthorizationClient client =
        GoogleSignIn.instance.authorizationClient;
    try {
      final GoogleSignInClientAuthorization authorization =
          await client.authorizationForScopes(scopes) ??
              await client.authorizeScopes(scopes);
      return authorization.accessToken;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const SignInCancelledException();
      }
      throw SignInFailedException(
        'Google no concedió el permiso solicitado.',
        cause: error,
      );
    }
  }

  @override
  Future<void> signOut() async {
    await _ensureInitialized();
    await GoogleSignIn.instance.signOut();
  }
}

/// Inicio de sesión con Google sobre Supabase Auth (RF-01).
///
/// Flujo nativo: selector de cuentas → ID token → `signInWithIdToken`.
/// Supabase crea la fila en `auth.users` y el trigger `on_auth_user_created`
/// crea la de `public.users`.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({
    required GoTrueClient authClient,
    required GoogleIdTokenSource googleIdTokenSource,
  })  : _authClient = authClient,
        _googleIdTokenSource = googleIdTokenSource;

  final GoTrueClient _authClient;
  final GoogleIdTokenSource _googleIdTokenSource;

  @override
  bool get isGoogleSignInAvailable => true;

  @override
  AppUser? get currentUser => _toAppUser(_authClient.currentUser);

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield currentUser;
    yield* _authClient.onAuthStateChange
        .map((authState) => _toAppUser(authState.session?.user));
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    final String idToken = await _googleIdTokenSource.obtainIdToken();
    try {
      final AuthResponse response = await _authClient.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      );
      final AppUser? user = _toAppUser(response.user);
      if (user == null) {
        throw const SignInFailedException('Supabase no devolvió el usuario.');
      }
      return user;
    } on AuthException catch (error) {
      throw SignInFailedException(
        'Supabase rechazó el inicio de sesión.',
        cause: error,
      );
    }
  }

  @override
  Future<void> signOut() async {
    await _authClient.signOut();
    await _googleIdTokenSource.signOut();
  }

  static AppUser? _toAppUser(User? user) {
    if (user == null) return null;
    final Map<String, dynamic> metadata = user.userMetadata ?? const {};
    return AppUser(
      id: user.id,
      email: user.email ?? '',
      displayName: (metadata['full_name'] ?? metadata['name']) as String?,
      photoUrl: (metadata['avatar_url'] ?? metadata['picture']) as String?,
    );
  }
}
