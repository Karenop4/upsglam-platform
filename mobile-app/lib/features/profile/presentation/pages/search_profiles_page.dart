import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand_widgets.dart';
import '../../../feed/domain/repositories/feed_repository.dart';
import '../../../studio/domain/repositories/processing_repository.dart';
import '../../domain/entities/user_profile_entity.dart';
import '../../domain/repositories/profile_repository.dart';
import 'profile_page.dart';

/// Capa: Presentation (Feature: profile - Search Profiles Page)
/// Responsabilidad: Búsqueda de usuarios por @username con debounce y acceso
///   directo a sus perfiles públicos.
class SearchProfilesPage extends StatefulWidget {
  final String currentUserId;
  final ProfileRepository profileRepository;
  final FeedRepository feedRepository;
  final ProcessingRepository processingRepository;
  final VoidCallback? onSocialChanged;

  const SearchProfilesPage({
    super.key,
    required this.currentUserId,
    required this.profileRepository,
    required this.feedRepository,
    required this.processingRepository,
    this.onSocialChanged,
  });

  @override
  State<SearchProfilesPage> createState() => _SearchProfilesPageState();
}

class _SearchProfilesPageState extends State<SearchProfilesPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;

  List<UserProfileEntity> _results = const [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _search(value);
    });
  }

  Future<void> _search(String query) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final profiles = await widget.profileRepository.searchProfiles(query);
      if (!mounted) return;
      setState(() {
        _results = profiles;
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
        _error = 'No se pudo realizar la búsqueda.';
        _isLoading = false;
      });
    }
  }

  void _openProfile(UserProfileEntity profile) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
          profileId: profile.id,
          currentUserId: widget.currentUserId,
          profileRepository: widget.profileRepository,
          feedRepository: widget.feedRepository,
          processingRepository: widget.processingRepository,
          onSocialChanged: widget.onSocialChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Buscar personas')),
      body: UpsGlamBackdrop(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                controller: _searchController,
                onChanged: _onQueryChanged,
                textInputAction: TextInputAction.search,
                onSubmitted: _search,
                decoration: InputDecoration(
                  hintText: 'Buscar por @username...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _searchController.clear();
                            _search('');
                          },
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: _buildResults(textTheme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResults(TextTheme textTheme) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.gold),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, style: textTheme.bodySmall, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => _search(_searchController.text),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (_results.isEmpty) {
      return Center(
        child: Text(
          'No encontramos usuarios con ese nombre.',
          style: textTheme.bodySmall,
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final profile = _results[index];
        final hasAvatar =
            profile.avatarUrl != null && profile.avatarUrl!.trim().isNotEmpty;
        final initial = profile.username.isNotEmpty
            ? profile.username[0].toUpperCase()
            : 'U';

        return ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.borderSubtle),
          ),
          tileColor: AppColors.midnightSurface.withValues(alpha: 0.85),
          onTap: () => _openProfile(profile),
          leading: Container(
            padding: const EdgeInsets.all(1.8),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppGradients.goldButton,
            ),
            child: CircleAvatar(
              radius: 22,
              backgroundColor: AppColors.midnightElevated,
              backgroundImage:
                  hasAvatar ? NetworkImage(profile.avatarUrl!) : null,
              child: hasAvatar
                  ? null
                  : Text(
                      initial,
                      style: const TextStyle(
                        color: AppColors.champagneLight,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
          title: Text(
            '@${profile.username}',
            style: textTheme.titleMedium?.copyWith(color: AppColors.textPrimary),
          ),
          subtitle: (profile.bio != null && profile.bio!.trim().isNotEmpty)
              ? Text(
                  profile.bio!.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall,
                )
              : null,
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textSecondary,
          ),
        );
      },
    );
  }
}
