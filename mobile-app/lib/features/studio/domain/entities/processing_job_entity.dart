/// Capa: Domain (Feature: studio - Entities)
/// Responsabilidad: Representación de un trabajo de procesamiento GPU y sus
///   métricas reales de ejecución CUDA (sin valores inventados).
class GpuMetricsEntity {
  final int imageWidth;
  final int imageHeight;
  final String blockDim;
  final String gridDim;
  final int totalThreads;
  final double kernelTimeMs;
  final double? transferTimeMs;
  final double? queueWaitMs;
  final String deviceName;

  const GpuMetricsEntity({
    required this.imageWidth,
    required this.imageHeight,
    required this.blockDim,
    required this.gridDim,
    required this.totalThreads,
    required this.kernelTimeMs,
    this.transferTimeMs,
    this.queueWaitMs,
    required this.deviceName,
  });
}

class ProcessingJobEntity {
  final String id;
  final String userId;
  final String filterCode;
  final String status; // QUEUED | PROCESSING | COMPLETED | FAILED
  final String? originalImageUrl;
  final String? processedImageUrl;
  final String? errorCode;
  final String? errorMessage;
  final GpuMetricsEntity? gpuMetrics;
  final double? totalTimeMs;
  final DateTime createdAt;
  final DateTime? completedAt;

  const ProcessingJobEntity({
    required this.id,
    required this.userId,
    required this.filterCode,
    required this.status,
    this.originalImageUrl,
    this.processedImageUrl,
    this.errorCode,
    this.errorMessage,
    this.gpuMetrics,
    this.totalTimeMs,
    required this.createdAt,
    this.completedAt,
  });

  bool get isCompleted => status == 'COMPLETED';
  bool get isFailed => status == 'FAILED';
}
