import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:vibetrip/core/providers/dependency_providers.dart';
import 'package:vibetrip/features/auth/domain/entities/app_user.dart';
import 'package:vibetrip/features/auth/domain/repositories/auth_repository.dart';
import 'package:vibetrip/features/auth/presentation/auth_providers.dart';
import 'package:vibetrip/features/profile/domain/entities/user_profile.dart';
import 'package:vibetrip/features/profile/presentation/user_profile_controller.dart';

import '../../helpers/app_harness.dart';

const AppUser ana = AppUser(id: 'cuenta-ana', email: 'ana@example.com');

/// Login disponible, sin Google ni Supabase reales.
class FakeAuthRepository implements AuthRepository {
  final StreamController<AppUser?> _changes =
      StreamController<AppUser?>.broadcast();
  AppUser? _currentUser;

  /// Lo que hará el próximo «Continuar con Google».
  Object? nextSignInError;

  @override
  bool get isGoogleSignInAvailable => true;

  @override
  AppUser? get currentUser => _currentUser;

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _currentUser;
    yield* _changes.stream;
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    final Object? error = nextSignInError;
    if (error != null) throw error;
    _currentUser = ana;
    _changes.add(ana);
    return ana;
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _changes.add(null);
  }
}

void main() {
  late FakeAuthRepository authRepository;

  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    authRepository = FakeAuthRepository();
  });

  Future<void> pumpWithLogin(WidgetTester tester) => pumpVibeTrip(
        tester,
        extraOverrides: [
          authRepositoryProvider.overrideWithValue(authRepository),
        ],
      );

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

  Future<UserProfile> currentProfile(WidgetTester tester) =>
      containerOf(tester).read(userProfileControllerProvider.future);

  testWidgets('sin sesión muestra el login; como invitado va al onboarding', (
    tester,
  ) async {
    await pumpWithLogin(tester);

    expect(find.text('Continuar con Google'), findsOneWidget);
    await tester.tap(find.text('Seguir como invitado'));
    await tester.pumpAndSettle();

    expect(find.text('¿Qué vibe buscas en tu viaje?'), findsOneWidget);
    expect(containerOf(tester).read(guestModeProvider), isTrue);
  });

  testWidgets('con Google el perfil queda a nombre de la cuenta (HU-07)', (
    tester,
  ) async {
    await pumpWithLogin(tester);

    await tester.tap(find.text('Continuar con Google'));
    await tester.pumpAndSettle();

    expect(find.text('¿Qué vibe buscas en tu viaje?'), findsOneWidget);
    expect((await currentProfile(tester)).id, ana.id);
  });

  testWidgets('cancelar el selector no muestra error; un fallo sí', (
    tester,
  ) async {
    await pumpWithLogin(tester);

    authRepository.nextSignInError = const SignInCancelledException();
    await tester.tap(find.text('Continuar con Google'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Continuar con Google'), findsOneWidget);

    authRepository.nextSignInError =
        const SignInFailedException('Supabase rechazó el inicio de sesión.');
    await tester.tap(find.text('Continuar con Google'));
    await tester.pumpAndSettle();
    expect(find.text('Supabase rechazó el inicio de sesión.'), findsOneWidget);
  });

  testWidgets(
      'el invitado inicia sesión desde Perfil sin repetir el onboarding y '
      'al cerrar sesión vuelve al login', (tester) async {
    await pumpWithLogin(tester);
    await tester.tap(find.text('Seguir como invitado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    final String guestId = (await currentProfile(tester)).id;

    await tester.tap(find.byTooltip('Mi perfil y privacidad'));
    await tester.pumpAndSettle();
    expect(find.text('Estás usando VibeTrip como invitado'), findsOneWidget);

    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();
    final UserProfile adopted = await currentProfile(tester);
    expect(adopted.id, ana.id);
    expect(adopted.id, isNot(guestId));
    expect(adopted.hasCompletedOnboarding, isTrue);
    expect(find.text('ana@example.com'), findsOneWidget);

    await tester.tap(find.text('Cerrar sesión').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(find.text('Continuar con Google'), findsOneWidget);
    final UserProfile afterSignOut = await currentProfile(tester);
    expect(afterSignOut.id, isNot(ana.id));
    expect(afterSignOut.hasCompletedOnboarding, isFalse);
  });
}
