import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/story_entity.dart';

/// Capa: Presentation (Feature: feed - Fullscreen Story Viewer)
/// Responsabilidad: Visor de historias efímeras (24h) estilo Instagram con
///   barras de progreso segmentadas, avance automático cada 5 segundos,
///   navegación táctil (izquierda/derecha), pausa al mantener presionado y
///   eliminación para el propietario.
class StoryViewerPage extends StatefulWidget {
  final List<StoryEntity> stories;
  final String currentUserId;
  final int initialIndex;
  final Future<void> Function(StoryEntity story)? onDeleteStory;

  const StoryViewerPage({
    super.key,
    required this.stories,
    required this.currentUserId,
    this.initialIndex = 0,
    this.onDeleteStory,
  });

  static Future<void> open(
    BuildContext context, {
    required List<StoryEntity> stories,
    required String currentUserId,
    int initialIndex = 0,
    Future<void> Function(StoryEntity story)? onDeleteStory,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => StoryViewerPage(
          stories: stories,
          currentUserId: currentUserId,
          initialIndex: initialIndex,
          onDeleteStory: onDeleteStory,
        ),
      ),
    );
  }

  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage>
    with SingleTickerProviderStateMixin {
  static const _storyDuration = Duration(seconds: 5);

  late final AnimationController _progressController;
  late List<StoryEntity> _stories;
  late int _currentIndex;
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    _stories = List<StoryEntity>.from(widget.stories);
    _currentIndex = widget.initialIndex.clamp(0, _stories.length - 1);
    _progressController = AnimationController(
      vsync: this,
      duration: _storyDuration,
    )..addStatusListener(_onAnimationStatus);
    _startCurrentStory();
  }

  @override
  void dispose() {
    _progressController.removeStatusListener(_onAnimationStatus);
    _progressController.dispose();
    super.dispose();
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _nextStory();
    }
  }

  void _startCurrentStory() {
    _progressController.stop();
    _progressController.value = 0;
    _progressController.forward();
  }

  void _nextStory() {
    if (_currentIndex < _stories.length - 1) {
      setState(() => _currentIndex++);
      _startCurrentStory();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _previousStory() {
    if (_currentIndex > 0) {
      setState(() => _currentIndex--);
      _startCurrentStory();
    } else {
      _startCurrentStory();
    }
  }

  void _pause() {
    if (_progressController.isAnimating) {
      _progressController.stop();
    }
  }

  void _resume() {
    if (!_isDeleting &&
        !_progressController.isAnimating &&
        _progressController.value < 1.0) {
      _progressController.forward();
    }
  }

  Future<void> _confirmDelete() async {
    final onDelete = widget.onDeleteStory;
    if (onDelete == null || _isDeleting || _stories.isEmpty) return;

    _pause();
    final story = _stories[_currentIndex];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.midnightSurface,
        title: const Text('Eliminar historia'),
        content: const Text('¿Seguro que deseas eliminar esta historia?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Eliminar',
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirmed != true) {
      _resume();
      return;
    }

    setState(() => _isDeleting = true);
    try {
      await onDelete(story);
      if (!mounted) return;
      _stories.removeAt(_currentIndex);
      if (_stories.isEmpty) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        if (_currentIndex >= _stories.length) {
          _currentIndex = _stories.length - 1;
        }
        _isDeleting = false;
      });
      _startCurrentStory();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      _resume();
    }
  }

  String _relativeTime(DateTime createdAt) {
    final diff = DateTime.now().difference(createdAt);
    if (diff.inSeconds < 60) return 'ahora';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min';
    return '${diff.inHours} h';
  }

  @override
  Widget build(BuildContext context) {
    if (_stories.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    final story = _stories[_currentIndex];
    final isOwner = story.userId == widget.currentUserId;
    final hasAvatar =
        story.authorAvatarUrl != null && story.authorAvatarUrl!.trim().isNotEmpty;
    final initial = story.authorUsername.isNotEmpty
        ? story.authorUsername[0].toUpperCase()
        : 'U';

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (_) => _pause(),
        onLongPressEnd: (_) => _resume(),
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 350) {
            Navigator.of(context).pop();
          }
        },
        onTapUp: (details) {
          final width = MediaQuery.of(context).size.width;
          if (details.globalPosition.dx < width * 0.3) {
            _previousStory();
          } else {
            _nextStory();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Imagen de la historia
            Image.network(
              story.imageUrl,
              fit: BoxFit.contain,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const Center(
                  child: CircularProgressIndicator(color: AppColors.gold),
                );
              },
              errorBuilder: (_, _, _) => const Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  color: AppColors.textMuted,
                  size: 48,
                ),
              ),
            ),

            // Gradiente superior para legibilidad
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 150,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.72),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Barras de progreso + cabecera del autor
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: _progressController,
                      builder: (context, _) {
                        return Row(
                          children: List.generate(_stories.length, (i) {
                            final value = i < _currentIndex
                                ? 1.0
                                : i == _currentIndex
                                    ? _progressController.value
                                    : 0.0;
                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: i == _stories.length - 1 ? 0 : 4,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: LinearProgressIndicator(
                                    value: value,
                                    minHeight: 2.8,
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.3),
                                    valueColor: const AlwaysStoppedAnimation(
                                      AppColors.champagneLight,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: AppColors.midnightElevated,
                          backgroundImage: hasAvatar
                              ? NetworkImage(story.authorAvatarUrl!)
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
                        const SizedBox(width: 10),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  story.authorUsername,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _relativeTime(story.createdAt),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isOwner && widget.onDeleteStory != null)
                          IconButton(
                            tooltip: 'Eliminar historia',
                            icon: _isDeleting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.champagneLight,
                                    ),
                                  )
                                : const Icon(
                                    Icons.delete_outline_rounded,
                                    color: Colors.white,
                                  ),
                            onPressed: _isDeleting ? null : _confirmDelete,
                          ),
                        IconButton(
                          tooltip: 'Cerrar',
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Texto inferior (si existe)
            if (story.caption != null && story.caption!.trim().isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(20, 32, 20, 36),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.8),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Text(
                        story.caption!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
