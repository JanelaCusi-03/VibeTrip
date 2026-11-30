/// Usuario autenticado (fila de `auth.users` en Supabase).
///
/// El [id] es el mismo que el de `users.id` y el del [UserProfile], de modo
/// que las políticas RLS (`id = auth.uid()`) protegen sus datos (RNF-07).
class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    this.displayName,
    this.photoUrl,
  });

  final String id;
  final String email;
  final String? displayName;
  final String? photoUrl;

  /// Nombre para mostrar: el de Google o, si no hay, la parte local del correo.
  String get preferredName {
    final String? name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final String localPart = email.split('@').first;
    return localPart.isEmpty ? 'Viajero' : localPart;
  }

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.id == id &&
      other.email == email &&
      other.displayName == displayName &&
      other.photoUrl == photoUrl;

  @override
  int get hashCode => Object.hash(id, email, displayName, photoUrl);

  @override
  String toString() => 'AppUser($id, $email)';
}
