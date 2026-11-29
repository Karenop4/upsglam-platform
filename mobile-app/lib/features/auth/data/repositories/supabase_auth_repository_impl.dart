import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/repositories/auth_repository.dart';

/// Capa: Data (Auth Repository Implementation)
/// Responsabilidad: Adaptador de Supabase Auth hacia el contrato de dominio.
///   Envía `username` en `data` para que el trigger SQL `on_auth_user_created`
///   cree el perfil en `profiles` y traduce excepciones del SDK a [Failure].
class SupabaseAuthRepositoryImpl implements AuthRepository {
  final SupabaseClient _client;

  SupabaseAuthRepositoryImpl(this._client);

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    try {
      await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    } on SocketException {
      throw const NetworkFailure(
        'Sin conexión a internet para iniciar sesión.',
      );
    } catch (e) {
      throw AuthFailure('Error al iniciar sesión: $e');
    }
  }

  @override
  Future<void> signUp({
    required String email,
    required String password,
    required String username,
  }) async {
    try {
      await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'username': username.trim()},
      );
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    } on SocketException {
      throw const NetworkFailure(
        'Sin conexión a internet para crear la cuenta.',
      );
    } catch (e) {
      throw AuthFailure('Error al registrar la cuenta: $e');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    } catch (e) {
      throw AuthFailure('Error al cerrar sesión: $e');
    }
  }

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  Stream<String?> get authStateChanges =>
      _client.auth.onAuthStateChange.map((state) => state.session?.user.id);
}
