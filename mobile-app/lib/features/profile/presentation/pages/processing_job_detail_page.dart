import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand_widgets.dart';
import '../../../feed/presentation/widgets/post_card.dart';
import '../../../studio/domain/entities/processing_job_entity.dart';
import '../../../studio/presentation/widgets/before_after_compare.dart';

/// Capa: Presentation (Feature: profile - Processing Job Detail)
/// Responsabilidad: Detalle de un procesamiento del historial GPU: la imagen
///   original (URL firmada del bucket privado) frente al resultado del filtro
///   y las métricas CUDA reales de la ejecución.
class ProcessingJobDetailPage extends StatelessWidget {
  final ProcessingJobEntity job;

  const ProcessingJobDetailPage({super.key, required this.job});

  bool get _hasOriginal => job.originalImageUrl?.isNotEmpty ?? false;
  bool get _hasResult => job.processedImageUrl?.isNotEmpty ?? false;

  double get _aspectRatio {
    final metrics = job.gpuMetrics;
    if (metrics == null || metrics.imageWidth <= 0 || metrics.imageHeight <= 0) {
      return 1;
    }
    return metrics.imageWidth / metrics.imageHeight;
  }

  Widget _network(String url) => Image.network(
        url,
        fit: BoxFit.contain,
        loadingBuilder: (context, child, progress) => progress == null
            ? child
            : const Center(child: CircularProgressIndicator(color: AppColors.gold)),
        errorBuilder: (_, _, _) => const Center(
          child: Icon(Icons.broken_image_outlined, color: AppColors.textMuted, size: 40),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final metrics = job.gpuMetrics;

    return Scaffold(
      appBar: AppBar(title: Text(job.filterCode)),
      body: UpsGlamBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: _aspectRatio,
                child: ColoredBox(
                  color: Colors.black,
                  child: _hasOriginal && _hasResult
                      ? BeforeAfterCompare(
                          original: _network(job.originalImageUrl!),
                          result: _network(job.processedImageUrl!),
                          resultLabel: job.filterCode,
                        )
                      : _hasResult
                          ? _network(job.processedImageUrl!)
                          : const Center(
                              child: Icon(Icons.memory_rounded,
                                  color: AppColors.textMuted, size: 40),
                            ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _hasOriginal && _hasResult
                  ? 'Arrastra el divisor para comparar la original con el resultado.'
                  : 'La imagen original no está disponible para este procesamiento.',
              style: textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ViewfinderCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Estado: ${job.status}', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(formatRelativeTime(job.createdAt), style: textTheme.bodySmall),
                  if (metrics != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Kernel: ${metrics.kernelTimeMs.toStringAsFixed(2)} ms\n'
                      'Imagen: ${metrics.imageWidth}x${metrics.imageHeight}\n'
                      'Grid ${metrics.gridDim} · Block ${metrics.blockDim}\n'
                      '${metrics.totalThreads} hilos\n'
                      '${metrics.deviceName}',
                      style: textTheme.bodyMedium?.copyWith(color: AppColors.champagneLight),
                    ),
                  ] else if (job.errorMessage?.isNotEmpty ?? false) ...[
                    const SizedBox(height: 12),
                    Text(
                      job.errorMessage!,
                      style: textTheme.bodyMedium?.copyWith(color: AppColors.error),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
