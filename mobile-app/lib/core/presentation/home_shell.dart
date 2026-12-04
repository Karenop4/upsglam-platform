import 'package:flutter/material.dart';

import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/feed/domain/repositories/feed_repository.dart';
import '../../features/feed/presentation/pages/feed_page.dart';
import '../../features/profile/domain/repositories/profile_repository.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/profile/presentation/pages/search_profiles_page.dart';
import '../../features/studio/domain/repositories/processing_repository.dart';
import '../config/api_config.dart';
import '../theme/app_theme.dart';

/// Capa: Presentation (Core Navigation Shell)
/// Responsabilidad: Contenedor autenticado estilo Instagram con 3 pestañas:
///   Feed (con barra de historias y subida de fotos), Buscar personas y Perfil.
class HomeShell extends StatefulWidget {
  final String currentUserId;
  final FeedRepository feedRepository;
  final ProfileRepository profileRepository;
  final ProcessingRepository processingRepository;
  final AuthRepository authRepository;
  final ApiConfig apiConfig;

  const HomeShell({
    super.key,
    required this.currentUserId,
    required this.feedRepository,
    required this.profileRepository,
    required this.processingRepository,
    required this.authRepository,
    required this.apiConfig,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _storiesSyncTrigger = ValueNotifier<int>(0);
  int _currentIndex = 0;
  late final List<Widget> _pages;

  void _notifySocialChanged() {
    _storiesSyncTrigger.value++;
  }

  @override
  void initState() {
    super.initState();
    _pages = [
      FeedPage(
        feedRepository: widget.feedRepository,
        profileRepository: widget.profileRepository,
        processingRepository: widget.processingRepository,
        currentUserId: widget.currentUserId,
        apiConfig: widget.apiConfig,
        storiesRefreshListenable: _storiesSyncTrigger,
      ),
      SearchProfilesPage(
        currentUserId: widget.currentUserId,
        profileRepository: widget.profileRepository,
        feedRepository: widget.feedRepository,
        processingRepository: widget.processingRepository,
        onSocialChanged: _notifySocialChanged,
      ),
      ProfilePage(
        profileId: widget.currentUserId,
        currentUserId: widget.currentUserId,
        profileRepository: widget.profileRepository,
        feedRepository: widget.feedRepository,
        processingRepository: widget.processingRepository,
        authRepository: widget.authRepository,
        apiConfig: widget.apiConfig,
        onSocialChanged: _notifySocialChanged,
      ),
    ];
  }

  @override
  void dispose() {
    _storiesSyncTrigger.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: _pages),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: AppColors.borderSubtle, width: 0.8),
          ),
        ),
        child: NavigationBar(
          backgroundColor: AppColors.midnightSurface,
          indicatorColor: AppColors.gold.withValues(alpha: 0.18),
          selectedIndex: _currentIndex,
          onDestinationSelected: (index) {
            setState(() => _currentIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(
                Icons.home_rounded,
                color: AppColors.champagneLight,
              ),
              label: 'Feed',
            ),
            NavigationDestination(
              icon: Icon(Icons.search_outlined),
              selectedIcon: Icon(
                Icons.search_rounded,
                color: AppColors.champagneLight,
              ),
              label: 'Buscar',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(
                Icons.person_rounded,
                color: AppColors.champagneLight,
              ),
              label: 'Perfil',
            ),
          ],
        ),
      ),
    );
  }
}
