import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../profile/domain/entities/user_profile_entity.dart';
import '../../domain/entities/story_entity.dart';

/// Capa: Presentation (Feature: feed - Stories Bar)
/// Responsabilidad: Barra superior tipo historias de Instagram (efímeras 24h),
///   totalmente separada de las publicaciones del feed.
class StoriesBar extends StatelessWidget {
  final UserProfileEntity? currentProfile;
  final List<StoryEntity> activeStories;
  final VoidCallback onCreateStory;
  final ValueChanged<List<StoryEntity>> onOpenStories;

  const StoriesBar({
    super.key,
    required this.currentProfile,
    required this.activeStories,
    required this.onCreateStory,
    required this.onOpenStories,
  });

  @override
  Widget build(BuildContext context) {
    final validStories = activeStories.where((s) => !s.isExpired).toList();
    final myId = currentProfile?.id;

    final myStories = myId == null
        ? const <StoryEntity>[]
        : validStories.where((s) => s.userId == myId).toList();

    // Agrupa las historias activas de otros usuarios manteniendo orden reciente.
    final groupedByUser = <String, List<StoryEntity>>{};
    for (final story in validStories) {
      if (story.userId == myId) continue;
      groupedByUser.putIfAbsent(story.userId, () => <StoryEntity>[]).add(story);
    }
    final otherGroups = groupedByUser.values.toList();

    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        itemCount: 1 + otherGroups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          if (index == 0) {
            final hasMyStories = myStories.isNotEmpty;
            return _StoryAvatarTile(
              label: 'Tu historia',
              avatarUrl: currentProfile?.avatarUrl,
              initial: (currentProfile?.username.isNotEmpty ?? false)
                  ? currentProfile!.username[0].toUpperCase()
                  : '+',
              hasActiveStoryRing: hasMyStories,
              showAddBadge: true,
              onTap: hasMyStories
                  ? () => onOpenStories(myStories)
                  : onCreateStory,
              onTapAddBadge: onCreateStory,
            );
          }

          final group = otherGroups[index - 1];
          final first = group.first;
          return _StoryAvatarTile(
            label: first.authorUsername,
            avatarUrl: first.authorAvatarUrl,
            initial: first.authorUsername.isNotEmpty
                ? first.authorUsername[0].toUpperCase()
                : 'U',
            hasActiveStoryRing: true,
            showAddBadge: false,
            onTap: () => onOpenStories(group),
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
  final bool hasActiveStoryRing;
  final bool showAddBadge;
  final VoidCallback onTap;
  final VoidCallback? onTapAddBadge;

  const _StoryAvatarTile({
    required this.label,
    required this.avatarUrl,
    required this.initial,
    required this.hasActiveStoryRing,
    required this.showAddBadge,
    required this.onTap,
    this.onTapAddBadge,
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
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient:
                        hasActiveStoryRing ? AppGradients.goldButton : null,
                    border: hasActiveStoryRing
                        ? null
                        : Border.all(
                            color: AppColors.borderDefault,
                            width: 1.5,
                          ),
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
                    child: GestureDetector(
                      onTap: onTapAddBadge ?? onTap,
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
