import 'dart:typed_data';

import '../../domain/entities/filter_option.dart';
import '../../domain/entities/processing_job_entity.dart';
import '../../domain/repositories/processing_repository.dart';
import '../datasources/processing_remote_datasource.dart';

/// Capa: Data (Feature: studio - Repository Implementation)
class ProcessingRepositoryImpl implements ProcessingRepository {
  final ProcessingRemoteDatasource remoteDatasource;

  ProcessingRepositoryImpl({required this.remoteDatasource});

  @override
  Future<List<FilterOption>> getFilters() => remoteDatasource.getFilters();

  @override
  Future<ProcessingJobEntity> processImage({
    required Uint8List imageBytes,
    required String fileExtension,
    required String filterCode,
    int? kernelSize,
    double? intensity,
  }) {
    return remoteDatasource.processImage(
      imageBytes: imageBytes,
      fileExtension: fileExtension,
      filterCode: filterCode,
      kernelSize: kernelSize,
      intensity: intensity,
    );
  }

  @override
  Future<List<ProcessingJobEntity>> getHistory({
    int limit = 20,
    int offset = 0,
  }) {
    return remoteDatasource.getHistory(limit: limit, offset: offset);
  }
}
