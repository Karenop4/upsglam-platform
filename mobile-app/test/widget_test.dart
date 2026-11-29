import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upsglam_mobile/core/config/api_config.dart';
import 'package:upsglam_mobile/core/errors/failures.dart';
import 'package:upsglam_mobile/core/network/dio_client.dart';
import 'package:upsglam_mobile/core/widgets/brand_widgets.dart';
import 'package:upsglam_mobile/features/auth/domain/repositories/auth_repository.dart';
import 'package:upsglam_mobile/main.dart';

class _FakeAuthRepository implements AuthRepository {
  final _controller = StreamController<String?>.broadcast();
  String? _userId;

  @override
  String? get currentUserId => _userId;

  @override
  Stream<String?> get authStateChanges => _controller.stream;

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    _userId = 'user-123';
    _controller.add(_userId);
  }

  @override
  Future<void> signUp({
    required String email,
    required String password,
    required String username,
  }) async {
    _userId = 'user-456';
    _controller.add(_userId);
  }

  @override
  Future<void> signOut() async {
    _userId = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  group('ApiConfig', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('normalizes trailing slashes and /api/v1 suffix', () async {
      final config = ApiConfig();
      await config.init();
      expect(config.baseUrl, ApiConfig.defaultBaseUrl);
      expect(config.apiBaseUrl, 'http://10.0.2.2:8080/api/v1');
      expect(config.healthUrl, 'http://10.0.2.2:8080/actuator/health');

      await config.setBaseUrl('  http://192.168.1.20:8080/api/v1///  ');
      expect(config.baseUrl, 'http://192.168.1.20:8080');
      expect(config.apiBaseUrl, 'http://192.168.1.20:8080/api/v1');
    });

    test('rejects invalid URLs', () async {
      final config = ApiConfig();
      expect(
        () => config.setBaseUrl('192.168.1.20:8080'),
        throwsArgumentError,
      );
      expect(
        () => config.setBaseUrl('ftp://192.168.1.20:8080'),
        throwsArgumentError,
      );
    });
  });

  group('DioClient.mapDioError', () {
    final request = RequestOptions(path: '/social/posts');

    test('maps status codes to domain failures', () {
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 401),
          ),
        ),
        isA<UnauthorizedFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 413),
          ),
        ),
        isA<PayloadTooLargeFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 429),
          ),
        ),
        isA<QueueFullFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 503),
          ),
        ),
        isA<GpuUnavailableFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            type: DioExceptionType.receiveTimeout,
          ),
        ),
        isA<TimeoutFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(
              requestOptions: request,
              statusCode: 500,
              data: {'message': 'Fallo interno controlado'},
            ),
          ),
        ).message,
        'Fallo interno controlado',
      );
    });
  });

  group('UpsGlamApp auth flow', () {
    testWidgets('transitions from LoginPage to active session and back', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final apiConfig = ApiConfig();
      await apiConfig.init();
      final authRepo = _FakeAuthRepository();
      addTearDown(authRepo.dispose);

      final dioClient = DioClient(
        apiConfig: apiConfig,
        tokenProvider: () => null,
      );

      await tester.pumpWidget(
        UpsGlamApp(
          apiConfig: apiConfig,
          dioClient: dioClient,
          authRepository: authRepo,
        ),
      );

      expect(
        find.widgetWithText(GoldGradientButton, 'Iniciar sesión'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'dev@ups.edu.ec',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'secret123',
      );
      await tester.tap(
        find.widgetWithText(GoldGradientButton, 'Iniciar sesión'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sesión activa'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.logout_rounded));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(GoldGradientButton, 'Iniciar sesión'),
        findsOneWidget,
      );
    });
  });
}
