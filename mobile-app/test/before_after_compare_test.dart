import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam_mobile/features/profile/presentation/pages/profile_history_page.dart';
import 'package:upsglam_mobile/features/studio/domain/entities/filter_option.dart';
import 'package:upsglam_mobile/features/studio/domain/entities/processing_job_entity.dart';
import 'package:upsglam_mobile/features/studio/domain/repositories/processing_repository.dart';
import 'package:upsglam_mobile/features/studio/presentation/widgets/before_after_compare.dart';

class _HistoryRepository implements ProcessingRepository {
  _HistoryRepository(this.jobs);
  final List<ProcessingJobEntity> jobs;

  @override
  Future<List<FilterOption>> getFilters() async => const [];

  @override
  Future<ProcessingJobEntity> processImage({
    required Uint8List imageBytes,
    required String fileExtension,
    required String filterCode,
    int? kernelSize,
    double? intensity,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<ProcessingJobEntity>> getHistory({int limit = 20, int offset = 0}) async =>
      jobs;
}

ProcessingJobEntity _job({String? original = 'https://cdn.example.test/original.jpg'}) =>
    ProcessingJobEntity(
      id: 'job-1',
      userId: 'me',
      filterCode: 'NITIDEZ',
      status: 'COMPLETED',
      originalImageUrl: original,
      processedImageUrl: 'https://cdn.example.test/processed.png',
      createdAt: DateTime.now().subtract(const Duration(minutes: 3)),
      gpuMetrics: const GpuMetricsEntity(
        imageWidth: 1280,
        imageHeight: 720,
        blockDim: '16x16x1',
        gridDim: '80x45x1',
        totalThreads: 921600,
        kernelTimeMs: 1.25,
        deviceName: 'RTX 3050',
      ),
    );

Widget _compare() => const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 300,
          child: BeforeAfterCompare(
            original: ColoredBox(color: Colors.red, key: Key('original')),
            result: ColoredBox(color: Colors.blue, key: Key('result')),
          ),
        ),
      ),
    );

double _handleX(WidgetTester tester) =>
    tester.getCenter(find.byKey(const Key('compare-handle'))).dx;

void main() {
  testWidgets('el comparador muestra ambas imágenes con sus etiquetas y el divisor al centro',
      (tester) async {
    await tester.pumpWidget(_compare());

    expect(find.byKey(const Key('original')), findsOneWidget);
    expect(find.byKey(const Key('result')), findsOneWidget);
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('Filtro'), findsOneWidget);
    final box = tester.getRect(find.byType(BeforeAfterCompare));
    expect(_handleX(tester), closeTo(box.center.dx, 1));
  });

  testWidgets('arrastrar o tocar mueve el divisor sin salirse de la imagen', (tester) async {
    await tester.pumpWidget(_compare());
    final box = tester.getRect(find.byType(BeforeAfterCompare));

    await tester.drag(find.byKey(const Key('compare-handle')), const Offset(100, 0));
    await tester.pump();
    expect(_handleX(tester), closeTo(box.center.dx + 100, 2));

    await tester.tapAt(Offset(box.left + box.width * 0.25, box.center.dy));
    await tester.pump();
    expect(_handleX(tester), closeTo(box.left + box.width * 0.25, 2));

    await tester.drag(find.byKey(const Key('compare-handle')), const Offset(-1000, 0));
    await tester.pump();
    expect(_handleX(tester), closeTo(box.left, 2));
  });

  testWidgets('en el historial, tocar un trabajo abre la comparación original vs filtrada',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ProfileHistoryPage(processingRepository: _HistoryRepository([_job()])),
    ));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('history-job-job-1')));
    await tester.pumpAndSettle();

    expect(find.byType(BeforeAfterCompare), findsOneWidget);
    expect(find.textContaining('1.25 ms'), findsOneWidget);
  });

  testWidgets('si la original ya no está disponible, el detalle muestra solo el resultado',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ProfileHistoryPage(processingRepository: _HistoryRepository([_job(original: null)])),
    ));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('history-job-job-1')));
    await tester.pumpAndSettle();

    expect(find.byType(BeforeAfterCompare), findsNothing);
    expect(find.textContaining('original no está disponible'), findsOneWidget);
  });
}
