/// Capa: Core (Domain Error Hierarchy)
/// Responsabilidad: Jerarquía de fallos tipados de dominio para evitar que la
///   capa Presentation interprete códigos HTTP o excepciones de SDK externos.
/// Regla de Dependencia: CERO dependencias de Dio, Supabase o Flutter Widgets.
abstract class Failure implements Exception {
  final String message;
  const Failure(this.message);

  @override
  String toString() => message;
}

class NetworkFailure extends Failure {
  const NetworkFailure([
    super.message =
        'Sin conexión con el servidor. Revisa tu red o la URL de la API.',
  ]);
}

class TimeoutFailure extends Failure {
  const TimeoutFailure([
    super.message =
        'Tiempo de espera agotado al comunicarse con el servidor.',
  ]);
}

class UnauthorizedFailure extends Failure {
  const UnauthorizedFailure([
    super.message =
        'Sesión expirada o no autorizada. Inicia sesión nuevamente.',
  ]);
}

class AuthFailure extends Failure {
  const AuthFailure([
    super.message = 'No se pudo completar la autenticación.',
  ]);
}

class QueueFullFailure extends Failure {
  const QueueFullFailure([
    super.message =
        'El servidor GPU está al límite de capacidad (429). Intenta en unos segundos.',
  ]);
}

class GpuUnavailableFailure extends Failure {
  const GpuUnavailableFailure([
    super.message =
        'El servicio de procesamiento GPU no está disponible (503).',
  ]);
}

class PayloadTooLargeFailure extends Failure {
  const PayloadTooLargeFailure([
    super.message =
        'El archivo enviado supera el tamaño máximo permitido (413).',
  ]);
}

class ServerFailure extends Failure {
  const ServerFailure([
    super.message = 'Error inesperado en el servidor.',
  ]);
}

class DownloadFailure extends Failure {
  const DownloadFailure([
    super.message = 'No se pudo descargar la imagen. Inténtalo de nuevo.',
  ]);
}
