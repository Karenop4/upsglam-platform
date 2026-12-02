import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/network/dio_client.dart';
import '../../domain/entities/filter_option.dart';
import '../../domain/entities/processing_job_entity.dart';

/// Capa: Data (Feature: studio - Remote REST Datasource)
/// Responsabilidad: Consumo de ms-processing a través del API Gateway
///   (`/processing/filters`, `/processing/jobs`, `/processing/history`).
class ProcessingRemoteDatasource {
  final DioClient dioClient;

  ProcessingRemoteDatasource({required this.dioClient});

  Future<List<FilterOption>> getFilters() async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/processing/filters',
      );
      final decoded = _decodeJson(response.data);
      final list = decoded is List ? decoded : const [];
      return list
          .whereType<Map>()
          .map((e) => _parseFilterOption(Map<String, dynamic>.from(e)))
          .toList();
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<ProcessingJobEntity> processImage({
    required Uint8List imageBytes,
    required String fileExtension,
    required String filterCode,
    int? kernelSize,
    double? intensity,
  }) async {
    final ext = _sanitizeExtension(fileExtension);
    final fields = <String, dynamic>{
      'image': MultipartFile.fromBytes(
        imageBytes,
        filename: 'photo.$ext',
      ),
      'filterCode': filterCode,
    };
    if (kernelSize != null) {
      fields['kernelSize'] = kernelSize.toString();
    }
    if (intensity != null) {
      fields['intensity'] = intensity.toStringAsFixed(2);
    }

    try {
      final response = await dioClient.client.post<dynamic>(
        '/processing/jobs',
        data: FormData.fromMap(fields),
      );
      final decoded = _decodeJson(response.data);
      return _parseJob(Map<String, dynamic>.from(decoded as Map));
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<List<ProcessingJobEntity>> getHistory({
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/processing/history',
        queryParameters: {'limit': limit, 'offset': offset},
      );
      final decoded = _decodeJson(response.data);
      final list = decoded is List ? decoded : const [];
      return list
          .whereType<Map>()
          .map((e) => _parseJob(Map<String, dynamic>.from(e)))
          .toList();
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  static FilterOption _parseFilterOption(Map<String, dynamic> json) {
    final rawParams = json['parameters'] is List ? json['parameters'] as List : const [];
    final params = rawParams.whereType<Map>().map((raw) {
      final map = Map<String, dynamic>.from(raw);
      final allowedRaw = map['allowedValues'];
      final allowed = allowedRaw is List
          ? allowedRaw.whereType<num>().map((n) => n.toDouble()).toList()
          : null;
      final minVal = (map['min'] as num?)?.toDouble() ?? 0.0;
      final maxVal = (map['max'] as num?)?.toDouble() ?? 1.0;
      final rawDefault = ((map['default'] ?? map['defaultValue']) as num?)?.toDouble();
      double resolvedDefault = (rawDefault ?? minVal).clamp(minVal, maxVal);
      if (allowed != null && allowed.isNotEmpty) {
        resolvedDefault = allowed.reduce(
          (a, b) => (a - resolvedDefault).abs() <= (b - resolvedDefault).abs() ? a : b,
        );
      }
      return FilterParameterSpec(
        name: map['name']?.toString() ?? '',
        type: map['type']?.toString() ?? 'float',
        defaultValue: resolvedDefault,
        min: minVal,
        max: maxVal,
        allowedValues: allowed,
        description: map['description']?.toString() ?? '',
      );
    }).toList();

    return FilterOption(
      code: json['code']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? json['code']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      kind: json['kind']?.toString() ?? '',
      parameters: params,
    );
  }

  static ProcessingJobEntity _parseJob(Map<String, dynamic> json) {
    GpuMetricsEntity? metrics;
    final rawMetrics = json['gpuMetrics'];
    if (rawMetrics is Map) {
      final m = Map<String, dynamic>.from(rawMetrics);
      metrics = GpuMetricsEntity(
        imageWidth: (m['imageWidth'] as num?)?.toInt() ?? 0,
        imageHeight: (m['imageHeight'] as num?)?.toInt() ?? 0,
        blockDim: _formatDim3(m['blockDim']),
        gridDim: _formatDim3(m['gridDim']),
        totalThreads: (m['totalThreads'] as num?)?.toInt() ?? 0,
        kernelTimeMs: (m['kernelTimeMs'] as num?)?.toDouble() ?? 0.0,
        transferTimeMs: (m['transferTimeMs'] as num?)?.toDouble(),
        queueWaitMs: (m['queueWaitMs'] as num?)?.toDouble(),
        deviceName: m['deviceName']?.toString() ?? 'NVIDIA GPU',
      );
    }

    return ProcessingJobEntity(
      id: json['id']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      filterCode: json['filterCode']?.toString() ?? '',
      status: json['status']?.toString() ?? 'UNKNOWN',
      originalImageUrl: json['originalImageUrl']?.toString(),
      processedImageUrl: json['processedImageUrl']?.toString(),
      errorCode: json['errorCode']?.toString(),
      errorMessage: json['errorMessage']?.toString(),
      gpuMetrics: metrics,
      totalTimeMs: (json['totalTimeMs'] as num?)?.toDouble(),
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'].toString())?.toLocal()
          : null,
    );
  }

  static String _formatDim3(dynamic raw) {
    if (raw is String) return raw;
    if (raw is Map) {
      final x = raw['x'] ?? 1;
      final y = raw['y'] ?? 1;
      final z = raw['z'] ?? 1;
      return '${x}x${y}x$z';
    }
    return '-';
  }

  static String _sanitizeExtension(String raw) {
    final cleaned = raw.toLowerCase().replaceAll('.', '').trim();
    if (cleaned == 'png' || cleaned == 'webp' || cleaned == 'jpg' || cleaned == 'jpeg') {
      return cleaned == 'jpeg' ? 'jpg' : cleaned;
    }
    return 'jpg';
  }

  Failure _unwrapFailure(DioException error) {
    if (error.error is Failure) {
      return error.error! as Failure;
    }
    return DioClient.mapDioError(error);
  }

  dynamic _decodeJson(dynamic raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      return jsonDecode(trimmed);
    }
    return raw;
  }
}
