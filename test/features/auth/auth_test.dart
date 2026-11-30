import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;
import 'package:vibetrip/core/domain/tag_vector.dart';
import 'package:vibetrip/features/auth/data/local_auth_repository.dart';
import 'package:vibetrip/features/auth/data/supabase_auth_repository.dart';
import 'package:vibetrip/features/auth/domain/entities/app_user.dart';
import 'package:vibetrip/features/auth/domain/repositories/auth_repository.dart';
import 'package:vibetrip/features/auth/domain/services/profile_account_linker.dart';
import 'package:vibetrip/features/profile/data/local_user_profile_repository.dart';
import 'package:vibetrip/features/profile/data/profile_remote_data_source.dart';
import 'package:vibetrip/features/profile/data/synced_user_profile_repository.dart';
import 'package:vibetrip/features/profile/data/user_profile_rows_mapper.dart';
import 'package:vibetrip/features/profile/domain/entities/user_profile.dart';

import '../../helpers/fixtures.dart';

const AppUser ana = AppUser(
  id: 'cuenta-ana',
  email: 'ana@example.com',
  displayName: 'Ana Quispe',
  photoUrl: 'https://example.com/ana.png',
);

class MockGoTrueClient extends Mock implements supabase.GoTrueClient {}

class MockGoogleIdTokenSource extends Mock implements GoogleIdTokenSource {}

class FakeProfileRemoteDataSource implements ProfileRemoteDataSource {
  final Map<String, UserProfile> profiles = <String, UserProfile>{};
  bool isOffline = false;
  int upserts = 0;

  @override
  Future<UserProfile?> fetchProfile(String accountId) async {
    if (isOffline) throw Exception('sin red');
    return profiles[accountId];
  }

  @override
  Future<void> upsertProfile(UserProfile profile) async {
    if (isOffline) throw Exception('sin red');
    upserts++;
    profiles[profile.id] = profile;
  }

  @override
  Future<void> deleteProfile(String accountId) async =>
      profiles.remove(accountId);
}

supabase.User supabaseUser(Map<String, dynamic> metadata) => supabase.User(
      id: ana.id,
      appMetadata: const <String, dynamic>{},
      userMetadata: metadata,
      aud: 'authenticated',
      email: ana.email,
      createdAt: '2026-11-30T00:00:00Z',
    );

void main() {
  group('AppUser', () {
    test('preferredName usa el nombre de Google o el correo', () {
      expect(ana.preferredName, 'Ana Quispe');
      expect(
        const AppUser(id: 'x', email: 'luis.mamani@example.com').preferredName,
        'luis.mamani',
      );
      expect(
        const AppUser(id: 'x', email: '', displayName: '  ').preferredName,
        'Viajero',
      );
    });

    test('igualdad por valor', () {
      expect(
        ana,
        const AppUser(
          id: 'cuenta-ana',
          email: 'ana@example.com',
          displayName: 'Ana Quispe',
          photoUrl: 'https://example.com/ana.png',
        ),
      );
      expect(ana, isNot(const AppUser(id: 'cuenta-ana', email: 'otro@x.com')));
      expect(ana.hashCode, isNot(0));
      expect(ana.toString(), contains('ana@example.com'));
    });
  });

  group('ProfileAccountLinker (HU-07)', () {
    const ProfileAccountLinker linker = ProfileAccountLinker();
    final UserProfile guest = buildProfile(
      id: 'invitado-uuid',
      preferences: <String, double>{'museo': 1},
    );

    test('un perfil de invitado se adopta con el id de la cuenta', () {
      final UserProfile linked = linker.link(
        user: ana,
        localProfile: guest,
        remoteProfile: null,
      );
      expect(linked.id, ana.id);
      expect(linked.displayName, 'Ana Quispe');
      expect(linked.currentVector, guest.currentVector);
      expect(linked.version, guest.version + 1);
    });

    test('el perfil de la nube con onboarding gana al de invitado', () {
      final UserProfile remote = buildProfile(
        id: ana.id,
        onboardingCompletedAt: DateTime.utc(2026, 11, 1),
      );
      expect(
        linker.link(user: ana, localProfile: guest, remoteProfile: remote),
        same(remote),
      );
    });

    test('un perfil remoto sin onboarding no pisa al invitado', () {
      final UserProfile emptyRemote = UserProfile.initial(id: ana.id);
      expect(
        linker
            .link(user: ana, localProfile: guest, remoteProfile: emptyRemote)
            .currentVector,
        guest.currentVector,
      );
    });

    test('si el local ya es de la cuenta se conserva', () {
      final UserProfile own = buildProfile(id: ana.id);
      expect(
        linker.link(user: ana, localProfile: own, remoteProfile: null),
        same(own),
      );
    });

    test('sin perfiles se crea uno nuevo con el nombre de Google', () {
      final UserProfile created =
          linker.link(user: ana, localProfile: null, remoteProfile: null);
      expect(created.id, ana.id);
      expect(created.displayName, 'Ana Quispe');
      expect(created.hasCompletedOnboarding, isFalse);

      final UserProfile emptyRemote = UserProfile.initial(id: ana.id);
      expect(
        linker.link(user: ana, localProfile: null, remoteProfile: emptyRemote),
        same(emptyRemote),
      );
    });

    test(
        'adoptedBy recorta el nombre a 60 y conserva el anterior si viene vacío',
        () {
      final UserProfile longName =
          guest.adoptedBy(accountId: 'x', displayName: 'A' * 80);
      expect(longName.displayName, hasLength(60));
      expect(
        guest.adoptedBy(accountId: 'x', displayName: '  ').displayName,
        guest.displayName,
      );
    });
  });

  test('las excepciones de login describen la causa', () {
    expect(
      const SignInCancelledException().toString(),
      'SignInCancelledException',
    );
    expect(
      const SignInFailedException('Sin red', cause: 'timeout').toString(),
      allOf(contains('Sin red'), contains('timeout')),
    );
  });

  group('LocalAuthRepository (modo invitado)', () {
    test('no ofrece login y nunca tiene usuario', () async {
      const LocalAuthRepository repository = LocalAuthRepository();
      expect(repository.isGoogleSignInAvailable, isFalse);
      expect(repository.currentUser, isNull);
      expect(await repository.authStateChanges().first, isNull);
      await expectLater(
        repository.signInWithGoogle(),
        throwsA(isA<SignInFailedException>()),
      );
      await repository.signOut();
    });
  });

  group('SupabaseAuthRepository', () {
    late MockGoTrueClient authClient;
    late MockGoogleIdTokenSource googleIdTokenSource;
    late SupabaseAuthRepository repository;

    setUpAll(() => registerFallbackValue(supabase.OAuthProvider.google));

    setUp(() {
      authClient = MockGoTrueClient();
      googleIdTokenSource = MockGoogleIdTokenSource();
      repository = SupabaseAuthRepository(
        authClient: authClient,
        googleIdTokenSource: googleIdTokenSource,
      );
    });

    test('canjea el ID token de Google en Supabase', () async {
      when(() => googleIdTokenSource.obtainIdToken())
          .thenAnswer((_) async => 'id-token');
      when(
        () => authClient.signInWithIdToken(
          provider: supabase.OAuthProvider.google,
          idToken: 'id-token',
        ),
      ).thenAnswer(
        (_) async => supabase.AuthResponse(
          user: supabaseUser(<String, dynamic>{
            'full_name': 'Ana Quispe',
            'avatar_url': 'https://example.com/ana.png',
          }),
        ),
      );

      expect(await repository.signInWithGoogle(), ana);
      expect(repository.isGoogleSignInAvailable, isTrue);
    });

    test('cancelar el selector no llama a Supabase', () async {
      when(() => googleIdTokenSource.obtainIdToken())
          .thenThrow(const SignInCancelledException());

      await expectLater(
        repository.signInWithGoogle(),
        throwsA(isA<SignInCancelledException>()),
      );
      verifyNever(
        () => authClient.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
        ),
      );
    });

    test('un rechazo de Supabase se traduce a SignInFailedException', () async {
      when(() => googleIdTokenSource.obtainIdToken())
          .thenAnswer((_) async => 'id-token');
      when(
        () => authClient.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
        ),
      ).thenThrow(const supabase.AuthException('token inválido'));

      await expectLater(
        repository.signInWithGoogle(),
        throwsA(isA<SignInFailedException>()),
      );

      when(
        () => authClient.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
        ),
      ).thenAnswer((_) async => supabase.AuthResponse());
      await expectLater(
        repository.signInWithGoogle(),
        throwsA(isA<SignInFailedException>()),
      );
    });

    test('authStateChanges emite el usuario actual y luego los cambios',
        () async {
      final StreamController<supabase.AuthState> changes =
          StreamController<supabase.AuthState>();
      when(() => authClient.currentUser).thenReturn(
        supabaseUser(<String, dynamic>{'name': 'Ana', 'picture': 'p.png'}),
      );
      when(() => authClient.onAuthStateChange)
          .thenAnswer((_) => changes.stream);

      final Future<List<AppUser?>> emitted =
          repository.authStateChanges().take(2).toList();
      changes.add(
        const supabase.AuthState(supabase.AuthChangeEvent.signedOut, null),
      );

      final List<AppUser?> users = await emitted;
      expect(users.first?.displayName, 'Ana');
      expect(users.first?.photoUrl, 'p.png');
      expect(users.last, isNull);
      await changes.close();
    });

    test('signOut cierra la sesión en Supabase y en Google', () async {
      when(() => authClient.signOut()).thenAnswer((_) async {});
      when(() => googleIdTokenSource.signOut()).thenAnswer((_) async {});

      await repository.signOut();

      verify(() => authClient.signOut()).called(1);
      verify(() => googleIdTokenSource.signOut()).called(1);
    });
  });

  group('UserProfileRowsMapper', () {
    final UserProfile profile = buildProfile(
      id: ana.id,
      preferences: <String, double>{'museo': 1, 'tranquilo': 0.5},
    );

    test('ida y vuelta por las filas de users y user_preference_vectors', () {
      final UserProfile restored = UserProfileRowsMapper.fromRows(
        userRow: UserProfileRowsMapper.toUserRow(profile),
        preferenceRow: UserProfileRowsMapper.toPreferenceRow(profile),
      );
      expect(restored.id, profile.id);
      expect(restored.currentVector, profile.currentVector);
      expect(restored.explicitVector, profile.explicitVector);
      expect(restored.defaultCompanion, profile.defaultCompanion);
      expect(restored.version, profile.version);
    });

    test('pgvector viaja como texto y también se aceptan listas', () {
      final String encoded = UserProfileRowsMapper.encodeVector(
        TagVector.fromTagWeights(<String, double>{'tranquilo': 1}),
      );
      expect(encoded, startsWith('[1.0,0.0'));
      expect(UserProfileRowsMapper.decodeVector(encoded), hasLength(48));
      expect(UserProfileRowsMapper.decodeVector(<Object>[1, 0.5]), <double>[
        1,
        0.5,
      ]);
      expect(UserProfileRowsMapper.decodeVector('[]'), isEmpty);
      expect(
        () => UserProfileRowsMapper.decodeVector(42),
        throwsFormatException,
      );
    });

    test('sin fila de vector se usan vectores en cero', () {
      final UserProfile restored = UserProfileRowsMapper.fromRows(
        userRow: UserProfileRowsMapper.toUserRow(profile),
        preferenceRow: null,
      );
      expect(restored.currentVector.isZero, isTrue);
      expect(restored.version, 1);
    });
  });

  group('SyncedUserProfileRepository', () {
    late FakeProfileRemoteDataSource remote;
    late LocalUserProfileRepository local;
    String? accountId;

    SyncedUserProfileRepository buildRepository() =>
        SyncedUserProfileRepository(
          localRepository: local,
          remoteDataSource: remote,
          currentAccountId: () => accountId,
        );

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      local = LocalUserProfileRepository(await SharedPreferences.getInstance());
      remote = FakeProfileRemoteDataSource();
      accountId = null;
    });

    test('como invitado guarda solo en el dispositivo', () async {
      final SyncedUserProfileRepository repository = buildRepository();
      await repository.saveProfile(buildProfile(id: 'invitado'));
      await repository.pendingSync;

      expect((await repository.loadProfile())?.id, 'invitado');
      expect(remote.upserts, 0);
    });

    test('con sesión sube el perfil de la cuenta', () async {
      accountId = ana.id;
      final SyncedUserProfileRepository repository = buildRepository();
      await repository.saveProfile(buildProfile(id: ana.id));
      await repository.pendingSync;

      expect(remote.profiles, contains(ana.id));
      expect(repository.lastSyncFailed, isFalse);
      expect((await repository.loadAccountProfile(ana.id))?.id, ana.id);
    });

    test('sin red guarda en el dispositivo y marca la sincronización fallida',
        () async {
      accountId = ana.id;
      remote.isOffline = true;
      final SyncedUserProfileRepository repository = buildRepository();
      await repository.saveProfile(buildProfile(id: ana.id));
      await repository.pendingSync;

      expect((await repository.loadProfile())?.id, ana.id);
      expect(repository.lastSyncFailed, isTrue);
      expect(await repository.loadAccountProfile(ana.id), isNull);
    });

    test('eliminar datos borra también la nube; olvidar solo el dispositivo',
        () async {
      accountId = ana.id;
      final SyncedUserProfileRepository repository = buildRepository();
      await repository.saveProfile(buildProfile(id: ana.id));
      await repository.pendingSync;

      await repository.clearLocalCopy();
      expect(await repository.loadProfile(), isNull);
      expect(remote.profiles, contains(ana.id));

      await repository.saveProfile(buildProfile(id: ana.id));
      await repository.pendingSync;
      await repository.deleteProfile();
      expect(await repository.loadProfile(), isNull);
      expect(remote.profiles, isNot(contains(ana.id)));
    });
  });
}
