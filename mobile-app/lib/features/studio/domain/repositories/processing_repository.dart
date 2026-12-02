import 'dart:typed_data';

import '../entities/filter_option.dart';
import '../entities/processing_job_entity.dart';

/// Capa: Domain (Feature: studio - Repository Contract)
abstract class ProcessingRepository {
  Future<List<FilterOption>> getFilters();

  Future<ProcessingJobEntity> processImage({
    required Uint8List imageBytes,
    required String fileExtension,
    required String filterCode,
    int? kernelSize,
    double? intensity,
  });

  Future<List<ProcessingJobEntity>> getHistory({
    int limit = 20,
    int offset = 0,
  });
}
