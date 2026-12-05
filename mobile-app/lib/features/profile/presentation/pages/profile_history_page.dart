import 'package:flutter/material.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand_widgets.dart';
import '../../../feed/presentation/widgets/post_card.dart';
import '../../../studio/domain/entities/processing_job_entity.dart';
import '../../../studio/domain/repositories/processing_repository.dart';
import 'processing_job_detail_page.dart';

/// Capa: Presentation (Feature: profile - GPU Processing History)
/// Responsabilidad: Muestra el historial de procesamientos GPU del usuario
///   autenticado (`GET /api/v1/processing/history`) con métricas reales CUDA.
class ProfileHistoryPage extends StatefulWidget {
  final ProcessingRepository processingRepository;

  const ProfileHistoryPage({
    super.key,
    required this.processingRepository,
  });

  @override
  State<ProfileHistoryPage> createState() => _ProfileHistoryPageState();
}

class _ProfileHistoryPageState extends State<ProfileHistoryPage> {
  List<ProcessingJobEntity> _jobs = const [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() {
      _isLoading = _jobs.isEmpty;
      _error = null;
    });
    try {
      final items = await widget.processingRepository.getHistory(limit: 30);
      if (!mounted) return;
      setState(() {
        _jobs = items;
        _isLoading = false;
      });
    } on Failure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar el historial de GPU.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial GPU'),
      ),
      body: UpsGlamBackdrop(
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final textTheme = Theme.of(context).textTheme;

    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.gold),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ViewfinderCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, style: textTheme.bodyMedium, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                GoldGradientButton(
                  label: 'Reintentar',
                  onPressed: _loadHistory,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_jobs.isEmpty) {
      return RefreshIndicator(
        color: AppColors.gold,
        backgroundColor: AppColors.midnightSurface,
        onRefresh: _loadHistory,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 80),
            ViewfinderCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.memory_rounded,
                    size: 44,
                    color: AppColors.champagneLight,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Sin procesamientos GPU aún',
                    style: textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Cuando apliques un filtro CUDA a una foto, aquí verás sus métricas de ejecución.',
                    style: textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.gold,
      backgroundColor: AppColors.midnightSurface,
      onRefresh: _loadHistory,
      child: ListView.separated(
        padding: const EdgeInsets.all(14),
        itemCount: _jobs.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final job = _jobs[index];
          final metrics = job.gpuMetrics;
          final statusColor = job.isCompleted
              ? AppColors.success
              : job.isFailed
                  ? AppColors.error
                  : AppColors.gold;

          return InkWell(
            key: Key('history-job-${job.id}'),
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ProcessingJobDetailPage(job: job),
              ),
            ),
            child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.midnightSurface.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: (job.processedImageUrl != null &&
                            job.processedImageUrl!.isNotEmpty)
                        ? Image.network(
                            job.processedImageUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              color: AppColors.midnightElevated,
                              child: const Icon(
                                Icons.image_outlined,
                                color: AppColors.textMuted,
                              ),
                            ),
                          )
                        : Container(
                            color: AppColors.midnightElevated,
                            child: Icon(
                              job.isFailed
                                  ? Icons.error_outline_rounded
                                  : Icons.memory_rounded,
                              color: statusColor,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              job.filterCode,
                              style: textTheme.titleMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Text(
                              job.status,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatRelativeTime(job.createdAt),
                        style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
                      ),
                      if (metrics != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Kernel: ${metrics.kernelTimeMs.toStringAsFixed(2)} ms · '
                          '${metrics.imageWidth}x${metrics.imageHeight}\n'
                          'Grid ${metrics.gridDim} · Block ${metrics.blockDim} · '
                          '${metrics.totalThreads} hilos\n'
                          '${metrics.deviceName}',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.champagneLight,
                            fontSize: 11.5,
                          ),
                        ),
                      ] else if (job.errorMessage != null &&
                          job.errorMessage!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          job.errorMessage!,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.error,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          );
        },
      ),
    );
  }
}
