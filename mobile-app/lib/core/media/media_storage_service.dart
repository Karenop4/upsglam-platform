import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../errors/failures.dart';

/// Capa: Core (Media Storage Contract)
/// Responsabilidad: Subir imágenes binarias (Uint8List, compatible con Android,
///   iOS y Web) al almacenamiento de medios y devolver su URL pública.
abstract class MediaStorageService {
  Future<String> uploadImage({
    required String userId,
    required String folder,
    required Uint8List bytes,
    required String fileExtension,
  });
}

class SupabaseMediaStorageService implements MediaStorageService {
  static const bucketName = 'upsglam-images';
  final SupabaseClient _client;

  SupabaseMediaStorageService(this._client);

  @override
  Future<String> uploadImage({
    required String userId,
    required String folder,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    final ext = _sanitizeExtension(fileExtension);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    // La política RLS storage_authenticated_upload exige iniciar con `{auth.uid()}/`
    final ownerId = _client.auth.currentUser?.id ?? userId;
    final objectPath = '$ownerId/$folder/$timestamp.$ext';
    final contentType = ext == 'png'
        ? 'image/png'
        : ext == 'webp'
            ? 'image/webp'
            : 'image/jpeg';

    try {
      await _client.storage.from(bucketName).uploadBinary(
            objectPath,
            bytes,
            fileOptions: FileOptions(
              contentType: contentType,
              upsert: false,
            ),
          );
      return _client.storage.from(bucketName).getPublicUrl(objectPath);
    } on StorageException catch (e) {
      throw ServerFailure('No se pudo subir la imagen: ${e.message}');
    } catch (_) {
      throw const NetworkFailure('Error de conexión al subir la imagen.');
    }
  }

  static String _sanitizeExtension(String raw) {
    final cleaned = raw.toLowerCase().replaceAll('.', '').trim();
    if (cleaned == 'png' || cleaned == 'webp' || cleaned == 'jpeg' || cleaned == 'jpg') {
      return cleaned == 'jpeg' ? 'jpg' : cleaned;
    }
    return 'jpg';
  }
}
