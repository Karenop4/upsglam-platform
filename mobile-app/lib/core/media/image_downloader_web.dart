import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../errors/failures.dart';

/// Implementación web: el navegador ignora el atributo `download` en enlaces a
/// otro dominio (Supabase Storage), así que primero se obtiene la imagen como
/// blob y se descarga desde una URL local con el nombre indicado.
Future<String> downloadImage(String url, {required String fileName}) async {
  try {
    final response = await web.window.fetch(url.toJS).toDart;
    if (!response.ok) {
      throw DownloadFailure(
        'No se pudo descargar la imagen (HTTP ${response.status}).',
      );
    }
    final blob = await response.blob().toDart;
    final objectUrl = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = objectUrl
      ..download = fileName
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(objectUrl);
    return 'Descarga iniciada: $fileName';
  } on DownloadFailure {
    rethrow;
  } catch (_) {
    throw const DownloadFailure(
      'No se pudo descargar la imagen. Revisa tu conexión.',
    );
  }
}
