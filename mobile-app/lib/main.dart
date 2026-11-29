import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/api_config.dart';
import 'core/config/api_settings_page.dart';
import 'core/network/dio_client.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/brand_widgets.dart';
import 'features/auth/data/repositories/supabase_auth_repository_impl.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/auth/presentation/pages/login_page.dart';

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
  final authRepository = SupabaseAuthRepositoryImpl(supabaseClient);

  runApp(
    UpsGlamApp(
      apiConfig: apiConfig,
      dioClient: dioClient,
      authRepository: authRepository,
    ),
  );
}

class UpsGlamApp extends StatelessWidget {
  final ApiConfig apiConfig;
  final DioClient dioClient;
  final AuthRepository authRepository;

  const UpsGlamApp({
    super.key,
    required this.apiConfig,
    required this.dioClient,
    required this.authRepository,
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
            // Aquí irá tu HomeShell con tabs (Feed, Studio, Profile)
            return _AuthenticatedPlaceholder(
              userId: userId,
              apiConfig: apiConfig,
              authRepository: authRepository,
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

class _AuthenticatedPlaceholder extends StatelessWidget {
  final String userId;
  final ApiConfig apiConfig;
  final AuthRepository authRepository;

  const _AuthenticatedPlaceholder({
    required this.userId,
    required this.apiConfig,
    required this.authRepository,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('UPSGlam'),
        actions: [
          IconButton(
            tooltip: 'Configuración de API',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ApiSettingsPage(apiConfig: apiConfig),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () => authRepository.signOut(),
          ),
        ],
      ),
      body: UpsGlamBackdrop(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: ViewfinderCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const UpsGlamLogoBadge(size: 84),
                      const SizedBox(height: 18),
                      Text(
                        'Sesión activa',
                        style: textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Ya estás dentro de UPSGlam.\n'
                        'Próximamente aquí verás tu Feed, Studio y Perfil.',
                        style: textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.midnightElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Text(
                          'ID: $userId',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.champagneLight,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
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
