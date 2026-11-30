import '../../../core/data/json_reading.dart';
import '../../../core/domain/tag_vector.dart';
import '../domain/entities/user_profile.dart';
import 'user_profile_json_mapper.dart';

/// Traduce [UserProfile] a las filas de `users` y `user_preference_vectors`
/// de Supabase, y de vuelta (E7).
///
/// pgvector viaja por PostgREST como texto `"[0.1,0.2,…]"`. Los favoritos y
/// descartes viven en `user_favorites` y en el log de interacciones; por ahora
/// se conservan solo en el dispositivo.
abstract final class UserProfileRowsMapper {
  static JsonMap toUserRow(UserProfile profile) => <String, Object?>{
        'id': profile.id,
        'display_name': profile.displayName,
        'default_budget_level': profile.defaultBudgetLevel,
        'default_companion': profile.defaultCompanion.wireName,
        'search_radius_m': profile.searchRadiusInMeters,
        'telemetry_consent': profile.hasTelemetryConsent,
        'onboarding_completed_at':
            profile.onboardingCompletedAt?.toUtc().toIso8601String(),
      };

  static JsonMap toPreferenceRow(UserProfile profile) => <String, Object?>{
        'user_id': profile.id,
        'explicit_vector': encodeVector(profile.explicitVector),
        'current_vector': encodeVector(profile.currentVector),
        'tag_weights': profile.currentVector.toTagWeights(),
        'selected_vibes': profile.selectedVibes,
        'interaction_count': profile.interactionCount,
        'version': profile.version,
        'last_decay_applied_at':
            profile.lastDecayAppliedAt?.toUtc().toIso8601String(),
      };

  /// `null` si la cuenta aún no tiene vector (no terminó el onboarding en
  /// ningún dispositivo): se usan vectores en cero.
  static UserProfile fromRows({
    required JsonMap userRow,
    required JsonMap? preferenceRow,
  }) {
    final List<double> zero = TagVector.zero().components;
    return UserProfileJsonMapper.fromJson(<String, Object?>{
      ...userRow,
      'explicit_vector': preferenceRow == null
          ? zero
          : decodeVector(preferenceRow['explicit_vector']),
      'current_vector': preferenceRow == null
          ? zero
          : decodeVector(preferenceRow['current_vector']),
      'selected_vibes': preferenceRow?['selected_vibes'] ?? const <String>[],
      'interaction_count': preferenceRow?['interaction_count'] ?? 0,
      'version': preferenceRow?['version'] ?? 1,
      'last_decay_applied_at': preferenceRow?['last_decay_applied_at'],
      'favorite_place_ids': const <String>[],
      'discarded_place_ids': const <String>[],
    });
  }

  /// Formato de entrada de pgvector: `[0.1,0.2,…]`.
  static String encodeVector(TagVector vector) =>
      '[${vector.components.join(',')}]';

  /// Acepta el texto de pgvector o una lista JSON de números.
  static List<double> decodeVector(Object? value) {
    if (value is List) {
      return <double>[
        for (final Object? item in value) (item! as num).toDouble(),
      ];
    }
    if (value is String) {
      final String inner = value.trim().replaceAll(RegExp(r'^\[|\]$'), '');
      if (inner.isEmpty) return const <double>[];
      return inner.split(',').map((item) => double.parse(item.trim())).toList();
    }
    throw FormatException('Vector con formato desconocido: $value');
  }
}
