import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/entities/user_profile.dart';
import '../domain/repositories/user_profile_repository.dart';
import 'profile_remote_data_source.dart';

/// Decorator (GoF) que agrega sincronización con la nube a un
/// [UserProfileRepository] local (E7, backlog #32).
///
/// - El dispositivo sigue siendo la fuente inmediata (Offline-First).
/// - Si el perfil pertenece a la cuenta con sesión iniciada, cada guardado se
///   sube a Supabase **sin bloquear la interfaz**; si falla (sin red), el
///   siguiente guardado vuelve a subir el perfil completo.
class SyncedUserProfileRepository implements UserProfileRepository {
  SyncedUserProfileRepository({
    required UserProfileRepository localRepository,
    required ProfileRemoteDataSource remoteDataSource,
    required String? Function() currentAccountId,
  })  : _localRepository = localRepository,
        _remoteDataSource = remoteDataSource,
        _currentAccountId = currentAccountId;

  final UserProfileRepository _localRepository;
  final ProfileRemoteDataSource _remoteDataSource;
  final String? Function() _currentAccountId;

  /// Última subida en curso; las pruebas la esperan para verificar el envío.
  @visibleForTesting
  Future<void> pendingSync = Future<void>.value();

  /// `true` si la última subida falló.
  bool lastSyncFailed = false;

  @override
  Future<UserProfile?> loadProfile() => _localRepository.loadProfile();

  /// Perfil de la cuenta en la nube; `null` si no existe o no hay red.
  Future<UserProfile?> loadAccountProfile(String accountId) async {
    try {
      return await _remoteDataSource.fetchProfile(accountId);
    } on Exception {
      return null;
    }
  }

  @override
  Future<void> saveProfile(UserProfile profile) async {
    await _localRepository.saveProfile(profile);
    if (_currentAccountId() != profile.id) return;
    pendingSync = _remoteDataSource.upsertProfile(profile).then(
          (_) => lastSyncFailed = false,
          onError: (Object _) => lastSyncFailed = true,
        );
    unawaited(pendingSync);
  }

  /// RF-16: borra el perfil del dispositivo y, con sesión, también de la nube.
  @override
  Future<void> deleteProfile() async {
    final UserProfile? profile = await _localRepository.loadProfile();
    await _localRepository.deleteProfile();
    final String? accountId = _currentAccountId();
    if (accountId != null && profile?.id == accountId) {
      await _remoteDataSource.deleteProfile(accountId);
    }
  }

  /// Al cerrar sesión: olvida la copia local sin tocar la nube.
  Future<void> clearLocalCopy() => _localRepository.deleteProfile();
}
