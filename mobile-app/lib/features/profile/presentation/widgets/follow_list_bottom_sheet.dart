import 'package:flutter/material.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../feed/domain/repositories/feed_repository.dart';
import '../../../studio/domain/repositories/processing_repository.dart';
import '../../domain/entities/user_profile_entity.dart';
import '../../domain/repositories/profile_repository.dart';
import '../pages/profile_page.dart';

/// Capa: Presentation (Feature: profile - Follow List Sheet)
/// Responsabilidad: Modal reutilizable para listar Seguidores o Siguiendo con
///   navegación directa al perfil de cada usuario.
class FollowListBottomSheet extends StatefulWidget {
  final String profileId;
  final String currentUserId;
  final bool isFollowers;
  final ProfileRepository profileRepository;
  final FeedRepository feedRepository;
  final ProcessingRepository processingRepository;
  final VoidCallback? onSocialChanged;

  const FollowListBottomSheet({
    super.key,
    required this.profileId,
    required this.currentUserId,
    required this.isFollowers,
    required this.profileRepository,
    required this.feedRepository,
    required this.processingRepository,
    this.onSocialChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required String profileId,
    required String currentUserId,
    required bool isFollowers,
    required ProfileRepository profileRepository,
    required FeedRepository feedRepository,
    required ProcessingRepository processingRepository,
    VoidCallback? onSocialChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.midnightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, _) => FollowListBottomSheet(
          profileId: profileId,
          currentUserId: currentUserId,
          isFollowers: isFollowers,
          profileRepository: profileRepository,
          feedRepository: feedRepository,
          processingRepository: processingRepository,
          onSocialChanged: onSocialChanged,
        ),
      ),
    );
  }

  @override
  State<FollowListBottomSheet> createState() => _FollowListBottomSheetState();
}

class _FollowListBottomSheetState extends State<FollowListBottomSheet> {
  List<UserProfileEntity> _users = const [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = widget.isFollowers
          ? await widget.profileRepository.getFollowers(widget.profileId, limit: 50)
          : await widget.profileRepository.getFollowing(widget.profileId, limit: 50);
      if (!mounted) return;
      setState(() {
        _users = list;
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
        _error = 'No se pudo cargar la lista.';
        _isLoading = false;
      });
    }
  }

  void _openUser(UserProfileEntity user) {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
          profileId: user.id,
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
    final title = widget.isFollowers ? 'Seguidores' : 'Siguiendo';
    final navBarBottom = MediaQuery.of(context).viewPadding.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: navBarBottom),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.borderDefault,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(title, style: textTheme.titleMedium),
          ),
          const Divider(height: 1, color: AppColors.borderSubtle),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.gold),
                  )
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: textTheme.bodySmall),
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: _load,
                              child: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      )
                    : _users.isEmpty
                        ? Center(
                            child: Text(
                              widget.isFollowers
                                  ? 'Aún no tiene seguidores.'
                                  : 'Aún no sigue a nadie.',
                              style: textTheme.bodySmall,
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(14),
                            itemCount: _users.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final user = _users[index];
                              final hasAvatar = user.avatarUrl != null &&
                                  user.avatarUrl!.trim().isNotEmpty;
                              final initial = user.username.isNotEmpty
                                  ? user.username[0].toUpperCase()
                                  : 'U';
                              return ListTile(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: const BorderSide(
                                    color: AppColors.borderSubtle,
                                  ),
                                ),
                                tileColor: AppColors.midnightElevated
                                    .withValues(alpha: 0.65),
                                onTap: () => _openUser(user),
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.midnightDeep,
                                  backgroundImage: hasAvatar
                                      ? NetworkImage(user.avatarUrl!)
                                      : null,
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
                                title: Text(
                                  '@${user.username}',
                                  style: textTheme.titleMedium?.copyWith(
                                    fontSize: 14.5,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                subtitle: (user.bio != null &&
                                        user.bio!.trim().isNotEmpty)
                                    ? Text(
                                        user.bio!.trim(),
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
                          ),
          ),
        ],
      ),
    );
  }
}
