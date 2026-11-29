import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Capa: Core (Configuration)
/// Responsabilidad: Gestión y persistencia de la URL base del API Gateway para
///   cambiar de entorno en caliente (emulador, red local o servidor remoto).
/// Regla de Dependencia: Puede ser consumido por DioClient y pantallas de
///   configuración. Prohibido importar widgets de UI o depender de features.
class ApiConfig {
  static const _keyBaseUrl = 'api_base_url';
  static String get defaultBaseUrl =>
      kIsWeb ? 'http://localhost:8080' : 'http://10.0.2.2:8080';

  String _baseUrl = defaultBaseUrl;

  /// Origen del Gateway sin barra final (ej. `http://10.0.2.2:8080`).
  String get baseUrl => _baseUrl;

  /// Base versionada para endpoints de negocio (`/api/v1`).
  String get apiBaseUrl => '$_baseUrl/api/v1';

  /// Endpoint público de salud del Gateway.
  String get healthUrl => '$_baseUrl/actuator/health';

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_keyBaseUrl);
    if (saved == null || saved.trim().isEmpty) {
      _baseUrl = defaultBaseUrl;
      return;
    }
    try {
      final normalized = normalizeAndValidate(saved);
      // 10.0.2.2 solo existe en emulador Android; en Web migrar a localhost.
      if (kIsWeb && normalized == 'http://10.0.2.2:8080') {
        _baseUrl = defaultBaseUrl;
        await prefs.setString(_keyBaseUrl, _baseUrl);
      } else {
        _baseUrl = normalized;
      }
    } on ArgumentError {
      _baseUrl = defaultBaseUrl;
    }
  }

  Future<void> setBaseUrl(String rawUrl) async {
    final normalized = normalizeAndValidate(rawUrl);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseUrl, normalized);
    _baseUrl = normalized;
  }

  Future<void> resetToDefault() => setBaseUrl(defaultBaseUrl);

  /// Normaliza y valida la URL raíz del Gateway.
  /// Si el usuario pega `/api/v1` al final, lo recorta automáticamente para
  /// mantener `/actuator/health` y `/api/v1/**` consistentes.
  static String normalizeAndValidate(String rawUrl) {
    var cleaned = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleaned.endsWith('/api/v1')) {
      cleaned = cleaned.substring(0, cleaned.length - '/api/v1'.length);
    }

    final uri = Uri.tryParse(cleaned);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw ArgumentError(
        'Ingresa una URL válida que inicie con http:// o https:// (ej. http://192.168.1.10:8080)',
      );
    }

    return cleaned;
  }
}
