import 'package:dio/dio.dart';

import '../config/api_config.dart';
import '../errors/failures.dart';

typedef AccessTokenProvider = String? Function();

/// Capa: Core (Network Infrastructure)
/// Responsabilidad: Cliente HTTP con interceptores para resolver dinámicamente
///   la URL base (`/api/v1`), adjuntar el JWT Bearer y traducir errores HTTP a
///   [Failure].
/// Regla de Dependencia: Depende de [ApiConfig] y [Failure]. Desacoplado del
///   SDK de Supabase mediante [AccessTokenProvider].
class DioClient {
  final Dio _dio;
  final ApiConfig apiConfig;
  final AccessTokenProvider tokenProvider;

  DioClient({
    required this.apiConfig,
    required this.tokenProvider,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                sendTimeout: const Duration(seconds: 30),
                receiveTimeout: const Duration(seconds: 60),
                headers: const {'Accept': 'application/json'},
              ),
            ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.baseUrl = apiConfig.apiBaseUrl;
          final token = tokenProvider();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          } else {
            options.headers.remove('Authorization');
          }
          handler.next(options);
        },
        onError: (error, handler) {
          final failure = mapDioError(error);
          handler.reject(
            DioException(
              requestOptions: error.requestOptions,
              response: error.response,
              type: error.type,
              error: failure,
              message: failure.message,
            ),
          );
        },
      ),
    );
  }

  Dio get client => _dio;

  static Failure mapDioError(DioException error) {
    if (error.error is Failure) {
      return error.error! as Failure;
    }

    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return const TimeoutFailure();
    }

    final statusCode = error.response?.statusCode;
    final serverMessage = _extractErrorMessage(error.response?.data);

    return switch (statusCode) {
      401 => UnauthorizedFailure(
          serverMessage ??
              'Sesión expirada o no autorizada. Inicia sesión nuevamente.',
        ),
      413 => PayloadTooLargeFailure(
          serverMessage ??
              'El archivo enviado supera el tamaño máximo permitido (413).',
        ),
      429 => QueueFullFailure(
          serverMessage ??
              'El servidor GPU está al límite de capacidad (429). Intenta en unos segundos.',
        ),
      503 => GpuUnavailableFailure(
          serverMessage ??
              'El servicio de procesamiento GPU no está disponible (503).',
        ),
      504 => TimeoutFailure(
          serverMessage ??
              'El servidor tardó demasiado en responder (504).',
        ),
      null => const NetworkFailure(),
      _ => ServerFailure(serverMessage ?? 'Error HTTP $statusCode'),
    };
  }

  static String? _extractErrorMessage(Object? data) {
    if (data is Map) {
      final message = data['message'] ?? data['error'] ?? data['detail'];
      if (message is String && message.trim().isNotEmpty) {
        return message.trim();
      }
    } else if (data is String && data.trim().isNotEmpty) {
      return data.trim();
    }
    return null;
  }
}
