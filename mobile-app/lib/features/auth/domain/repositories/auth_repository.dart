/// Capa: Domain (Auth Repository Contract)
/// Responsabilidad: Contrato puro de autenticación independiente del proveedor.
/// Regla de Dependencia: CERO imports de Supabase, Dio o Flutter Widgets.
abstract class AuthRepository {
  Future<void> signIn({
    required String email,
    required String password,
  });

  Future<void> signUp({
    required String email,
    required String password,
    required String username,
  });

  Future<void> signOut();

  String? get currentUserId;

  /// Emite el ID del usuario autenticado o `null` cuando no hay sesión activa.
  Stream<String?> get authStateChanges;
}
