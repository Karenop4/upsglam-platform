import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/post_entity.dart';

/// Capa: Presentation (Feature: feed - Post Card Widget)
/// Responsabilidad: Tarjeta fotográfica editorial con like optimista, acceso a
///   comentarios y acciones de propietario (editar caption / eliminar).
class PostCard extends StatelessWidget {
  final PostEntity post;
  final bool isOwner;
  final VoidCallback onToggleLike;
  final VoidCallback onOpenComments;
  final VoidCallback? onEditCaption;
  final VoidCallback? onDeletePost;

  const PostCard({
    super.key,
    required this.post,
    required this.isOwner,
    required this.onToggleLike,
    required this.onOpenComments,
    this.onEditCaption,
    this.onDeletePost,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.midnightSurface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabecera: avatar, @username, tiempo relativo y menú propio
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
            child: Row(
              children: [
                _AuthorAvatar(
                  username: post.authorUsername,
                  avatarUrl: post.authorAvatarUrl,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '@${post.authorUsername}',
                        style: textTheme.titleMedium?.copyWith(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        formatRelativeTime(post.createdAt),
                        style: textTheme.bodySmall?.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (isOwner)
                  PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      color: AppColors.textSecondary,
                    ),
                    color: AppColors.midnightElevated,
                    onSelected: (value) {
                      if (value == 'edit') {
                        onEditCaption?.call();
                      } else if (value == 'delete') {
                        onDeletePost?.call();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('Editar descripción'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: AppColors.error,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Eliminar',
                              style: TextStyle(color: AppColors.error),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Imagen protagonista
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: Container(
                color: AppColors.midnightDeep,
                child: Image.network(
                  post.imageUrl,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    final total = loadingProgress.expectedTotalBytes;
                    final value = total != null
                        ? loadingProgress.cumulativeBytesLoaded / total
                        : null;
                    return Center(
                      child: CircularProgressIndicator(
                        value: value,
                        strokeWidth: 2.2,
                        color: AppColors.gold,
                      ),
                    );
                  },
                  errorBuilder: (context, error, stackTrace) {
                    return const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.broken_image_outlined,
                            color: AppColors.textMuted,
                            size: 40,
                          ),
                          SizedBox(height: 8),
                          Text(
                            'No se pudo cargar la foto',
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),

          // Barra de acciones (likes + comentarios)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 14, 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: post.likedByMe ? 'Quitar me gusta' : 'Me gusta',
                  onPressed: onToggleLike,
                  icon: Icon(
                    post.likedByMe
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: post.likedByMe
                        ? const Color(0xFFFF6B81)
                        : AppColors.champagneLight,
                  ),
                ),
                Text(
                  '${post.likesCount}',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 14),
                IconButton(
                  tooltip: 'Comentarios',
                  onPressed: onOpenComments,
                  icon: const Icon(
                    Icons.mode_comment_outlined,
                    color: AppColors.champagneLight,
                  ),
                ),
                Text(
                  '${post.commentsCount}',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          // Caption
          if (post.caption != null && post.caption!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: RichText(
                text: TextSpan(
                  style: textTheme.bodyMedium,
                  children: [
                    TextSpan(
                      text: '@${post.authorUsername}  ',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.champagneLight,
                      ),
                    ),
                    TextSpan(text: post.caption!.trim()),
                  ],
                ),
              ),
            )
          else
            const SizedBox(height: 10),
        ],
      ),
    );
  }
}

class _AuthorAvatar extends StatelessWidget {
  final String username;
  final String? avatarUrl;

  const _AuthorAvatar({required this.username, this.avatarUrl});

  @override
  Widget build(BuildContext context) {
    final initial =
        username.isNotEmpty ? username[0].toUpperCase() : 'U';
    final hasAvatar = avatarUrl != null && avatarUrl!.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(1.6),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppGradients.goldButton,
      ),
      child: CircleAvatar(
        radius: 19,
        backgroundColor: AppColors.midnightElevated,
        backgroundImage: hasAvatar ? NetworkImage(avatarUrl!) : null,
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
    );
  }
}

String formatRelativeTime(DateTime dateTime) {
  final diff = DateTime.now().difference(dateTime);
  if (diff.inSeconds < 60) return 'ahora';
  if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'hace ${diff.inHours} h';
  if (diff.inDays == 1) return 'ayer';
  if (diff.inDays < 7) return 'hace ${diff.inDays} días';
  final day = dateTime.day.toString().padLeft(2, '0');
  final month = dateTime.month.toString().padLeft(2, '0');
  return '$day/$month/${dateTime.year}';
}
