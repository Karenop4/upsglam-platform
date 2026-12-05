import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam_mobile/features/studio/domain/entities/processing_job_entity.dart';
import 'package:upsglam_mobile/features/studio/presentation/state/gpu_result_cache.dart';

ProcessingJobEntity _job(String id, String filter) => ProcessingJobEntity(
  id: id,
  userId: 'user-1',
  filterCode: filter,
  status: 'COMPLETED',
  processedImageUrl: 'https://example.test/$id.png',
  createdAt: DateTime(2026, 12, 4),
);

void main() {
  group('GpuResultCache', () {
    test(
      'devuelve el resultado ya procesado para el mismo filtro y parámetros',
      () {
        final cache = GpuResultCache();
        final media = _job('1', 'MEDIA');
        cache.put(
          filterCode: 'MEDIA',
          kernelSize: 5,
          intensity: null,
          job: media,
        );

        expect(
          cache.get(filterCode: 'MEDIA', kernelSize: 5, intensity: null),
          same(media),
        );
      },
    );

    test('distingue filtros y parámetros distintos', () {
      final cache = GpuResultCache();
      cache.put(
        filterCode: 'MEDIA',
        kernelSize: 5,
        intensity: null,
        job: _job('1', 'MEDIA'),
      );

      expect(
        cache.get(filterCode: 'MEDIA', kernelSize: 7, intensity: null),
        isNull,
      );
      expect(
        cache.get(filterCode: 'EXTRA_2', kernelSize: 5, intensity: null),
        isNull,
      );
      expect(
        cache.get(filterCode: 'NITIDEZ', kernelSize: null, intensity: 1.0),
        isNull,
      );
    });

    test(
      'Suavizado -> Pixel Art -> Suavizado reutiliza el primer resultado',
      () {
        final cache = GpuResultCache();
        final media = _job('1', 'MEDIA');
        final pixel = _job('2', 'EXTRA_2');
        cache.put(
          filterCode: 'MEDIA',
          kernelSize: 5,
          intensity: null,
          job: media,
        );
        cache.put(
          filterCode: 'EXTRA_2',
          kernelSize: 80,
          intensity: null,
          job: pixel,
        );

        expect(
          cache.get(filterCode: 'MEDIA', kernelSize: 5, intensity: null),
          same(media),
        );
        expect(
          cache.get(filterCode: 'EXTRA_2', kernelSize: 80, intensity: null),
          same(pixel),
        );
      },
    );

    test(
      'la intensidad se compara redondeada para evitar ruido de punto flotante',
      () {
        final cache = GpuResultCache();
        final job = _job('1', 'NITIDEZ');
        cache.put(
          filterCode: 'NITIDEZ',
          kernelSize: null,
          intensity: 1.2,
          job: job,
        );

        expect(
          cache.get(
            filterCode: 'NITIDEZ',
            kernelSize: null,
            intensity: 1.2000000001,
          ),
          same(job),
        );
        expect(
          cache.get(filterCode: 'NITIDEZ', kernelSize: null, intensity: 1.25),
          isNull,
        );
      },
    );

    test('clear() descarta todo al cambiar de imagen', () {
      final cache = GpuResultCache();
      cache.put(
        filterCode: 'MEDIA',
        kernelSize: 5,
        intensity: null,
        job: _job('1', 'MEDIA'),
      );
      cache.clear();

      expect(
        cache.get(filterCode: 'MEDIA', kernelSize: 5, intensity: null),
        isNull,
      );
    });
  });
}
