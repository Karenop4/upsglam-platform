import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/api_config.dart';
import 'core/media/media_storage_service.dart';
import 'core/network/dio_client.dart';
import 'core/presentation/home_shell.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/brand_widgets.dart';
import 'features/auth/data/repositories/supabase_auth_repository_impl.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/auth/presentation/pages/login_page.dart';
import 'features/feed/data/datasources/social_realtime_datasource.dart';
import 'features/feed/data/datasources/social_remote_datasource.dart';
import 'features/feed/data/repositories/feed_repository_impl.dart';
import 'features/feed/domain/repositories/feed_repository.dart';
import 'features/profile/data/repositories/profile_repository_impl.dart';
import 'features/profile/domain/repositories/profile_repository.dart';
import 'features/studio/data/datasources/processing_remote_datasource.dart';
import 'features/studio/data/repositories/processing_repository_impl.dart';
import 'features/studio/domain/repositories/processing_repository.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final apiConfig = ApiConfig();
  await apiConfig.init();

  if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
    runApp(const _MissingConfigApp());
    return;
  }

  await Supabase.initialize(
    url: _supabaseUrl,
    publishableKey: _supabaseAnonKey,
  );

  final supabaseClient = Supabase.instance.client;
  final dioClient = DioClient(
    apiConfig: apiConfig,
    tokenProvider: () => supabaseClient.auth.currentSession?.accessToken,
  );
  final mediaStorageService = SupabaseMediaStorageService(supabaseClient);
  final authRepository = SupabaseAuthRepositoryImpl(supabaseClient);
  final profileRepository = ProfileRepositoryImpl(
    dioClient: dioClient,
    mediaStorageService: mediaStorageService,
  );
  final processingRepository = ProcessingRepositoryImpl(
    remoteDatasource: ProcessingRemoteDatasource(dioClient: dioClient),
  );
  final feedRepository = FeedRepositoryImpl(
    remoteDatasource: SocialRemoteDatasource(dioClient: dioClient),
    realtimeDatasource: SocialRealtimeDatasource(supabaseClient),
    mediaStorageService: mediaStorageService,
  );

  runApp(
    UpsGlamApp(
      apiConfig: apiConfig,
      dioClient: dioClient,
      authRepository: authRepository,
      profileRepository: profileRepository,
      processingRepository: processingRepository,
      feedRepository: feedRepository,
    ),
  );
}

class UpsGlamApp extends StatelessWidget {
  final ApiConfig apiConfig;
  final DioClient dioClient;
  final AuthRepository authRepository;
  final ProfileRepository profileRepository;
  final ProcessingRepository processingRepository;
  final FeedRepository feedRepository;

  const UpsGlamApp({
    super.key,
    required this.apiConfig,
    required this.dioClient,
    required this.authRepository,
    required this.profileRepository,
    required this.processingRepository,
    required this.feedRepository,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UPSGlam',
      debugShowCheckedModeBanner: false,
      theme: UpsGlamTheme.dark,
      home: StreamBuilder<String?>(
        initialData: authRepository.currentUserId,
        stream: authRepository.authStateChanges,
        builder: (context, snapshot) {
          final userId = snapshot.data ?? authRepository.currentUserId;
          if (userId != null) {
            return HomeShell(
              key: ValueKey(userId),
              currentUserId: userId,
              feedRepository: feedRepository,
              profileRepository: profileRepository,
              processingRepository: processingRepository,
              authRepository: authRepository,
              apiConfig: apiConfig,
            );
          }
          return LoginPage(
            authRepository: authRepository,
            apiConfig: apiConfig,
          );
        },
      ),
    );
  }
}

class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UPSGlam',
      debugShowCheckedModeBanner: false,
      theme: UpsGlamTheme.dark,
      home: const Scaffold(
        body: UpsGlamBackdrop(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Faltan variables de entorno de Supabase.\n\n'
                'Ejecuta la app con:\n'
                'flutter run \\\n'
                '  --dart-define=SUPABASE_URL=https://TU_PROYECTO.supabase.co \\\n'
                '  --dart-define=SUPABASE_ANON_KEY=tu_publishable_key',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
