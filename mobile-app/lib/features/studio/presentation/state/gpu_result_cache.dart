import '../../domain/entities/processing_job_entity.dart';

/// Capa: Presentation (Feature: studio)
/// Responsabilidad: Recordar los resultados GPU ya obtenidos para la imagen
///   actual, indexados por filtro y parámetros efectivos. Al volver a un filtro
///   ya aplicado (p. ej. Suavizado -> Pixel Art -> Suavizado) se reutiliza el
///   resultado en vez de enviar otro trabajo a la GPU. Se vacía al cambiar de
///   imagen, porque los resultados solo son válidos para la imagen procesada.
class GpuResultCache {
  final Map<String, ProcessingJobEntity> _jobs = {};

  static String _key(String filterCode, int? kernelSize, double? intensity) {
    // La intensidad viene de un slider: se redondea para que 1.2 y
    // 1.2000000001 se consideren el mismo parámetro.
    final i = intensity == null ? '-' : intensity.toStringAsFixed(3);
    return '$filterCode|${kernelSize ?? '-'}|$i';
  }

  ProcessingJobEntity? get({
    required String filterCode,
    required int? kernelSize,
    required double? intensity,
  }) => _jobs[_key(filterCode, kernelSize, intensity)];

  void put({
    required String filterCode,
    required int? kernelSize,
    required double? intensity,
    required ProcessingJobEntity job,
  }) {
    _jobs[_key(filterCode, kernelSize, intensity)] = job;
  }

  void clear() => _jobs.clear();
}
