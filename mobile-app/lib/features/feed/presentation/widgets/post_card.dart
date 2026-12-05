import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/post_entity.dart';

/// Capa: Presentation (Feature: feed - Post Card Widget)
/// Responsabilidad: Tarjeta fotográfica editorial con like optimista, acceso a
///   comentarios, descarga de la imagen (cualquier usuario) y acciones de
///   propietario (editar caption / eliminar).
class PostCard extends StatelessWidget {
  final PostEntity post;
  final bool isOwner;
  final VoidCallback onToggleLike;
  final VoidCallback onOpenComments;
  final VoidCallback? onDownload;
  final VoidCallback? onEditCaption;
  final VoidCallback? onDeletePost;

  const PostCard({
    super.key,
    required this.post,
    required this.isOwner,
    required this.onToggleLike,
    required this.onOpenComments,
    this.onDownload,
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
                if (isOwner || onDownload != null)
                  PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      color: AppColors.textSecondary,
                    ),
                    color: AppColors.midnightElevated,
                    onSelected: (value) {
                      if (value == 'download') {
                        onDownload?.call();
                      } else if (value == 'edit') {
                        onEditCaption?.call();
                      } else if (value == 'delete') {
                        onDeletePost?.call();
                      }
                    },
                    itemBuilder: (_) => [
                      if (onDownload != null)
                        const PopupMenuItem(
                          value: 'download',
                          child: Row(
                            children: [
                              Icon(Icons.download_rounded, size: 18),
                              SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  'Descargar imagen',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (isOwner) ...const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 18),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Editar descripción',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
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
                            Flexible(
                              child: Text(
                                'Eliminar',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: AppColors.error),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ],
                    ],
                  ),
              ],
            ),
          ),

          // Imagen protagonista (doble toque = me gusta)
          _DoubleTapLike(
            key: Key('post-image-${post.id}'),
            alreadyLiked: post.likedByMe,
            onLike: onToggleLike,
            child: ClipRRect(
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

/// Doble toque sobre la imagen: da "me gusta" (nunca lo quita, como en las
/// redes sociales) y muestra un corazón animado sobre la foto.
class _DoubleTapLike extends StatefulWidget {
  final bool alreadyLiked;
  final VoidCallback onLike;
  final Widget child;

  const _DoubleTapLike({
    super.key,
    required this.alreadyLiked,
    required this.onLike,
    required this.child,
  });

  @override
  State<_DoubleTapLike> createState() => _DoubleTapLikeState();
}

class _DoubleTapLikeState extends State<_DoubleTapLike>
    with SingleTickerProviderStateMixin {
  late final AnimationController _heart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _showHeart = false);
      }
    });
  bool _showHeart = false;

  @override
  void dispose() {
    _heart.dispose();
    super.dispose();
  }

  void _onDoubleTap() {
    if (!widget.alreadyLiked) widget.onLike();
    setState(() => _showHeart = true);
    _heart.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: _onDoubleTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          if (_showHeart)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _heart,
                builder: (context, _) {
                  final v = _heart.value;
                  // Crece con rebote, se mantiene y se desvanece al final.
                  final scale = v < 0.35
                      ? Curves.easeOutBack.transform(v / 0.35)
                      : 1.0;
                  final opacity = v < 0.7 ? 1.0 : (1 - (v - 0.7) / 0.3);
                  return Opacity(
                    opacity: opacity.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: scale,
                      child: const Icon(
                        Icons.favorite_rounded,
                        key: Key('double-tap-heart'),
                        color: Colors.white,
                        size: 110,
                        shadows: [Shadow(blurRadius: 24, color: Colors.black54)],
                      ),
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
