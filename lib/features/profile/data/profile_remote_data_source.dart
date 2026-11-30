import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/json_reading.dart';
import '../domain/entities/user_profile.dart';
import 'user_profile_rows_mapper.dart';

/// Perfil de la cuenta en la nube (tablas `users` y `user_preference_vectors`).
abstract interface class ProfileRemoteDataSource {
  /// `null` si la cuenta aún no tiene fila en `users`.
  Future<UserProfile?> fetchProfile(String accountId);

  Future<void> upsertProfile(UserProfile profile);

  /// RF-16: borra la fila de `users`; `ON DELETE CASCADE` borra el vector,
  /// los favoritos y el log de interacciones.
  Future<void> deleteProfile(String accountId);
}

/// Implementación con PostgREST. RLS (`id = auth.uid()`) garantiza que cada
/// cuenta solo lea y escriba sus propias filas (RNF-07).
class SupabaseProfileRemoteDataSource implements ProfileRemoteDataSource {
  const SupabaseProfileRemoteDataSource(this._client);

  final SupabaseClient _client;

  @override
  Future<UserProfile?> fetchProfile(String accountId) async {
    final JsonMap? userRow =
        await _client.from('users').select().eq('id', accountId).maybeSingle();
    if (userRow == null) return null;
    final JsonMap? preferenceRow = await _client
        .from('user_preference_vectors')
        .select()
        .eq('user_id', accountId)
        .maybeSingle();
    return UserProfileRowsMapper.fromRows(
      userRow: userRow,
      preferenceRow: preferenceRow,
    );
  }

  @override
  Future<void> upsertProfile(UserProfile profile) async {
    await _client
        .from('users')
        .upsert(UserProfileRowsMapper.toUserRow(profile));
    await _client
        .from('user_preference_vectors')
        .upsert(UserProfileRowsMapper.toPreferenceRow(profile));
  }

  @override
  Future<void> deleteProfile(String accountId) =>
      _client.from('users').delete().eq('id', accountId);
}
