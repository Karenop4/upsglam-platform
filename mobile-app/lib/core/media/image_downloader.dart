import 'image_downloader_io.dart'
    if (dart.library.js_interop) 'image_downloader_web.dart'
    as platform;

/// Capa: Core (Media Download)
/// Responsabilidad: Descargar o guardar la imagen de una publicación.
///   - Android / iOS / Windows / macOS: la guarda en la galería del sistema
///     (paquete `gal`), en el álbum "UPSGlam".
///   - Web: dispara la descarga del navegador con el nombre indicado.
/// Devuelve un mensaje de éxito para la interfaz y lanza [DownloadFailure]
/// si la descarga o el guardado fallan.
Future<String> downloadImage(String url, {required String fileName}) =>
    platform.downloadImage(url, fileName: fileName);

/// Nombre de archivo seguro: `upsglam_<id>.<ext>`, con la extensión de la URL.
String imageFileNameFor(String id, String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  final dot = path.lastIndexOf('.');
  final ext = dot >= 0 ? path.substring(dot + 1).toLowerCase() : '';
  const allowed = {'png', 'jpg', 'jpeg', 'webp'};
  final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  return 'upsglam_$safeId.${allowed.contains(ext) ? ext : 'png'}';
}
