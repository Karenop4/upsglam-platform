import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../profile/domain/entities/user_profile_entity.dart';

/// Capa: Presentation (Feature: feed - Stories Bar)
/// Responsabilidad: Barra superior tipo historias de Instagram con botón "Tu
///   historia" (+) para subir fotos y accesos rápidos a perfiles recientes.
class StoriesBar extends StatelessWidget {
  final UserProfileEntity? currentProfile;
  final List<UserProfileEntity> profiles;
  final VoidCallback onCreatePost;
  final ValueChanged<UserProfileEntity> onTapProfile;

  const StoriesBar({
    super.key,
    required this.currentProfile,
    required this.profiles,
    required this.onCreatePost,
    required this.onTapProfile,
  });

  @override
  Widget build(BuildContext context) {
    final others = profiles
        .where((p) => p.id != currentProfile?.id)
        .take(15)
        .toList();

    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        itemCount: 1 + others.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _StoryAvatarTile(
              label: 'Tu historia',
              avatarUrl: currentProfile?.avatarUrl,
              initial: (currentProfile?.username.isNotEmpty ?? false)
                  ? currentProfile!.username[0].toUpperCase()
                  : '+',
              showAddBadge: true,
              onTap: onCreatePost,
            );
          }

          final profile = others[index - 1];
          return _StoryAvatarTile(
            label: profile.username,
            avatarUrl: profile.avatarUrl,
            initial: profile.username.isNotEmpty
                ? profile.username[0].toUpperCase()
                : 'U',
            showAddBadge: false,
            onTap: () => onTapProfile(profile),
          );
        },
      ),
    );
  }
}

class _StoryAvatarTile extends StatelessWidget {
  final String label;
  final String? avatarUrl;
  final String initial;
  final bool showAddBadge;
  final VoidCallback onTap;

  const _StoryAvatarTile({
    required this.label,
    required this.avatarUrl,
    required this.initial,
    required this.showAddBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasAvatar = avatarUrl != null && avatarUrl!.trim().isNotEmpty;

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(2.4),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppGradients.goldButton,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.midnightDeep,
                    ),
                    child: CircleAvatar(
                      radius: 28,
                      backgroundColor: AppColors.midnightElevated,
                      backgroundImage:
                          hasAvatar ? NetworkImage(avatarUrl!) : null,
                      child: hasAvatar
                          ? null
                          : Text(
                              initial,
                              style: const TextStyle(
                                color: AppColors.champagneLight,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ),
                if (showAddBadge)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        gradient: AppGradients.goldButton,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.midnightDeep,
                          width: 2,
                        ),
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        size: 16,
                        color: AppColors.midnightDeep,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: AppColors.textPrimary,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
