import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:gal/gal.dart';

import '../errors/failures.dart';

/// Implementación para Android, iOS, Windows y macOS: descarga los bytes y los
/// guarda en la galería del sistema mediante `gal`.
Future<String> downloadImage(String url, {required String fileName}) async {
  final Uint8List bytes;
  try {
    final response = await Dio().get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    final data = response.data;
    if (data == null || data.isEmpty) throw const DownloadFailure();
    bytes = Uint8List.fromList(data);
  } on DownloadFailure {
    rethrow;
  } catch (_) {
    throw const DownloadFailure(
      'No se pudo descargar la imagen. Revisa tu conexión.',
    );
  }

  try {
    if (!await Gal.hasPermission(toAlbum: true)) {
      final granted = await Gal.requestPermission(toAlbum: true);
      if (!granted) {
        throw const DownloadFailure(
          'Permite el acceso a la galería para guardar la imagen.',
        );
      }
    }
    final name = fileName.contains('.')
        ? fileName.substring(0, fileName.lastIndexOf('.'))
        : fileName;
    await Gal.putImageBytes(bytes, album: 'UPSGlam', name: name);
    return 'Imagen guardada en la galería (álbum UPSGlam)';
  } on DownloadFailure {
    rethrow;
  } on GalException catch (e) {
    throw DownloadFailure(
      'No se pudo guardar en la galería: ${e.type.message}',
    );
  }
}
