import '../../../profile/domain/entities/user_profile.dart';
import '../entities/app_user.dart';

/// Decide qué perfil usar cuando el usuario inicia sesión (HU-07).
///
/// Casos:
/// 1. La cuenta ya tiene un perfil en la nube con onboarding completo:
///    se usa ese (el usuario cambió de celular o reinstaló la app).
/// 2. Hay un perfil local de invitado: se **adopta** con el id de la cuenta,
///    así no tiene que repetir el onboarding y sus gustos se suben a la nube.
/// 3. No hay nada: perfil nuevo con el nombre de la cuenta de Google.
class ProfileAccountLinker {
  const ProfileAccountLinker();

  UserProfile link({
    required AppUser user,
    required UserProfile? localProfile,
    required UserProfile? remoteProfile,
  }) {
    if (localProfile?.id == user.id) {
      return localProfile!;
    }
    if (remoteProfile != null && remoteProfile.hasCompletedOnboarding) {
      return remoteProfile;
    }
    if (localProfile != null) {
      return localProfile.adoptedBy(
        accountId: user.id,
        displayName: user.preferredName,
      );
    }
    return remoteProfile ??
        UserProfile.initial(id: user.id, displayName: user.preferredName);
  }
}
