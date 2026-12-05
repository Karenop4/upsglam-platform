import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/story_entity.dart';
import '../../domain/entities/story_reaction_entity.dart';

/// Capa: Presentation (Feature: feed - Fullscreen Story Viewer)
/// Responsabilidad: Visor de historias efímeras (24h) con los controles
///   habituales de las redes sociales:
///   - El tiempo de cada historia ([storyDuration]) empieza a contar solo
///     cuando su imagen terminó de cargar; la siguiente se precarga.
///   - Tocar a la derecha avanza y a la izquierda regresa.
///   - Mantener presionado pausa y oculta la interfaz; al soltar continúa.
///   - Deslizar hacia abajo cierra; hacia arriba, en una historia propia,
///     muestra quién reaccionó.
///   - Historias ajenas: barra de reacciones con el catálogo de emojis (tocar
///     el mismo emoji otra vez quita la reacción).
///   - Historias propias: "N reacciones" con la lista y opción de eliminar.
class StoryViewerPage extends StatefulWidget {
  /// Tiempo visible de cada historia una vez cargada su imagen.
  static const storyDuration = Duration(seconds: 30);

  final List<StoryEntity> stories;
  final String currentUserId;
  final int initialIndex;
  final Future<void> Function(StoryEntity story)? onDeleteStory;

  /// Reacciona con un emoji del catálogo o quita la reacción (`null`).
  final Future<void> Function(StoryEntity story, String? emoji)? onReact;

  /// Permite sustituir la carga de imágenes en tests. Por defecto, red.
  final ImageProvider Function(String url)? imageProviderFor;

  const StoryViewerPage({
    super.key,
    required this.stories,
    required this.currentUserId,
    this.initialIndex = 0,
    this.onDeleteStory,
    this.onReact,
    this.imageProviderFor,
  });

  static Future<void> open(
    BuildContext context, {
    required List<StoryEntity> stories,
    required String currentUserId,
    int initialIndex = 0,
    Future<void> Function(StoryEntity story)? onDeleteStory,
    Future<void> Function(StoryEntity story, String? emoji)? onReact,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => StoryViewerPage(
          stories: stories,
          currentUserId: currentUserId,
          initialIndex: initialIndex,
          onDeleteStory: onDeleteStory,
          onReact: onReact,
        ),
      ),
    );
  }

  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage>
    with TickerProviderStateMixin {
  late final AnimationController _progressController;
  late final AnimationController _burstController;
  late List<StoryEntity> _stories;
  late int _currentIndex;

  final Map<String, ImageProvider> _providers = {};
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  bool _imageReady = false;
  bool _imageFailed = false;

  bool _isHeld = false; // mantener presionado
  bool _modalOpen = false; // diálogo u hoja inferior abiertos
  bool _isDeleting = false;
  String? _burstEmoji;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _stories = List<StoryEntity>.from(widget.stories);
    _currentIndex = widget.initialIndex.clamp(0, _stories.length - 1);
    _progressController = AnimationController(
      vsync: this,
      duration: StoryViewerPage.storyDuration,
      // Es un temporizador, no una animación decorativa: con "animaciones
      // reducidas" en el sistema (prefers-reduced-motion), Flutter acelera
      // 20x las animaciones normales y 30 s se volvían 1,5 s.
      animationBehavior: AnimationBehavior.preserve,
    )..addStatusListener(_onAnimationStatus);
    _burstController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _burstEmoji = null);
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // La resolución de imágenes necesita el contexto (MediaQuery): se arranca
    // aquí la primera vez y no en initState.
    if (!_started && _stories.isNotEmpty) {
      _started = true;
      _loadCurrentStory();
    }
  }

  @override
  void dispose() {
    _stopListeningImage();
    _progressController.removeStatusListener(_onAnimationStatus);
    _progressController.dispose();
    _burstController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ carga

  ImageProvider _providerFor(StoryEntity story) => _providers.putIfAbsent(
        story.imageUrl,
        () => (widget.imageProviderFor ?? NetworkImage.new)(story.imageUrl),
      );

  void _stopListeningImage() {
    final stream = _imageStream;
    final listener = _imageListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _imageStream = null;
    _imageListener = null;
  }

  /// Reinicia el progreso y espera a que la imagen cargue antes de contar.
  void _loadCurrentStory() {
    _progressController.stop();
    _progressController.value = 0;
    _stopListeningImage();
    _imageReady = false;
    _imageFailed = false;

    final story = _stories[_currentIndex];
    final stream = _providerFor(story).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (_, _) => _onImageSettled(story, failed: false),
      onError: (_, _) => _onImageSettled(story, failed: true),
    );
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
  }

  void _onImageSettled(StoryEntity story, {required bool failed}) {
    if (!mounted || _stories.isEmpty || _stories[_currentIndex].id != story.id) {
      return;
    }
    if (_imageReady) return;
    setState(() {
      _imageReady = true;
      _imageFailed = failed;
    });
    _resumeIfAllowed();
    // Precarga la siguiente para que no haya espera al avanzar.
    if (_currentIndex + 1 < _stories.length) {
      precacheImage(_providerFor(_stories[_currentIndex + 1]), context)
          .catchError((_) {});
    }
  }

  // --------------------------------------------------------------- control

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _nextStory();
  }

  void _resumeIfAllowed() {
    if (_imageReady &&
        !_isHeld &&
        !_modalOpen &&
        !_isDeleting &&
        !_progressController.isAnimating &&
        _progressController.value < 1.0) {
      _progressController.forward();
    }
  }

  void _pause() {
    if (_progressController.isAnimating) _progressController.stop();
  }

  void _nextStory() {
    if (_currentIndex < _stories.length - 1) {
      setState(() => _currentIndex++);
      _loadCurrentStory();
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  void _previousStory() {
    if (_currentIndex > 0) setState(() => _currentIndex--);
    _loadCurrentStory();
  }

  void _setHeld(bool held) {
    setState(() => _isHeld = held);
    held ? _pause() : _resumeIfAllowed();
  }

  /// Pausa mientras hay un diálogo u hoja abierta y reanuda al cerrarla.
  Future<T?> _whilePaused<T>(Future<T?> Function() action) async {
    setState(() => _modalOpen = true);
    _pause();
    try {
      return await action();
    } finally {
      if (mounted) {
        setState(() => _modalOpen = false);
        _resumeIfAllowed();
      }
    }
  }

  // ------------------------------------------------------------- acciones

  Future<void> _react(String emoji) async {
    final onReact = widget.onReact;
    if (onReact == null || _stories.isEmpty) return;
    final index = _currentIndex;
    final previous = _stories[index];
    final next = previous.myReaction == emoji ? null : emoji;

    setState(() {
      _stories[index] = previous.withMyReaction(next);
      _burstEmoji = next;
    });
    if (next != null) _burstController.forward(from: 0);

    try {
      await onReact(previous, next);
    } catch (_) {
      if (!mounted) return;
      setState(() => _stories[index] = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo enviar tu reacción.')),
      );
    }
  }

  Future<void> _showReactions(StoryEntity story) {
    return _whilePaused(
      () => showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.midnightSurface,
        showDragHandle: true,
        builder: (_) => _ReactionsSheet(reactions: story.reactions),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final onDelete = widget.onDeleteStory;
    if (onDelete == null || _isDeleting || _stories.isEmpty) return;

    final story = _stories[_currentIndex];
    final confirmed = await _whilePaused(
      () => showDialog<bool>(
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
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() => _isDeleting = true);
    _pause();
    try {
      await onDelete(story);
      if (!mounted) return;
      _stories.removeAt(_currentIndex);
      if (_stories.isEmpty) {
        Navigator.of(context).maybePop();
        return;
      }
      setState(() {
        if (_currentIndex >= _stories.length) {
          _currentIndex = _stories.length - 1;
        }
        _isDeleting = false;
      });
      _loadCurrentStory();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      _resumeIfAllowed();
    }
  }

  String _relativeTime(DateTime createdAt) {
    final diff = DateTime.now().difference(createdAt);
    if (diff.inSeconds < 60) return 'ahora';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min';
    return '${diff.inHours} h';
  }

  // ---------------------------------------------------------------- vista

  @override
  Widget build(BuildContext context) {
    if (_stories.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    final story = _stories[_currentIndex];
    final isOwner = story.userId == widget.currentUserId;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (_) => _setHeld(true),
        onLongPressEnd: (_) => _setHeld(false),
        onLongPressCancel: () {
          if (_isHeld) _setHeld(false);
        },
        onVerticalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity > 350) {
            Navigator.of(context).maybePop();
          } else if (velocity < -350 && isOwner) {
            _showReactions(story);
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
            Image(
              image: _providerFor(story),
              fit: BoxFit.contain,
              gaplessPlayback: false,
              loadingBuilder: (context, child, progress) {
                if (progress == null && _imageReady) return child;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    const Center(
                      child: CircularProgressIndicator(color: AppColors.gold),
                    ),
                  ],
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

            // Reacción recién enviada (animación central)
            if (_burstEmoji != null)
              IgnorePointer(
                child: Center(
                  child: AnimatedBuilder(
                    animation: _burstController,
                    builder: (context, _) {
                      final t = Curves.easeOutBack.transform(
                        _burstController.value.clamp(0.0, 1.0),
                      );
                      return Opacity(
                        opacity: (1 - _burstController.value).clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 0.6 + t * 1.2,
                          child: Text(
                            _burstEmoji!,
                            style: const TextStyle(fontSize: 72),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

            // Interfaz: se oculta al mantener presionado
            AnimatedOpacity(
              key: const Key('story-overlay'),
              opacity: _isHeld ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: _isHeld,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildTopGradient(),
                    _buildHeader(story, isOwner),
                    _buildBottom(story, isOwner),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopGradient() {
    return Positioned(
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
    );
  }

  Widget _buildHeader(StoryEntity story, bool isOwner) {
    final hasAvatar =
        story.authorAvatarUrl != null && story.authorAvatarUrl!.trim().isNotEmpty;
    final initial =
        story.authorUsername.isNotEmpty ? story.authorUsername[0].toUpperCase() : 'U';

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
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
                              backgroundColor: Colors.white.withValues(alpha: 0.3),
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
                    backgroundImage:
                        hasAvatar ? NetworkImage(story.authorAvatarUrl!) : null,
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
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
              if (_imageFailed)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'No se pudo cargar la imagen',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottom(StoryEntity story, bool isOwner) {
    final hasCaption = story.caption != null && story.caption!.trim().isNotEmpty;
    final count = story.reactions.length;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 32, 16, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black.withValues(alpha: 0.8), Colors.transparent],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasCaption)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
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
              if (isOwner)
                TextButton.icon(
                  onPressed: () => _showReactions(story),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                  label: Text(
                    count == 0
                        ? 'Sin reacciones aún'
                        : count == 1
                            ? '1 reacción'
                            : '$count reacciones',
                  ),
                )
              else if (widget.onReact != null)
                _ReactionBar(selected: story.myReaction, onSelected: _react),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra con el catálogo de reacciones; la seleccionada se resalta.
class _ReactionBar extends StatelessWidget {
  final String? selected;
  final ValueChanged<String> onSelected;

  const _ReactionBar({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final emoji in storyReactionCatalog)
            Expanded(
              child: Tooltip(
                message: selected == emoji ? 'Quitar reacción' : 'Reaccionar $emoji',
                child: InkResponse(
                  onTap: () => onSelected(emoji),
                  radius: 24,
                  child: AnimatedScale(
                    scale: selected == emoji ? 1.3 : 1.0,
                    duration: const Duration(milliseconds: 160),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: selected == emoji
                          ? BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.champagneLight.withValues(alpha: 0.25),
                            )
                          : null,
                      alignment: Alignment.center,
                      child: Text(emoji, style: const TextStyle(fontSize: 24)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Lista de quién reaccionó a una historia propia.
class _ReactionsSheet extends StatelessWidget {
  final List<StoryReactionEntity> reactions;

  const _ReactionsSheet({required this.reactions});

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final r in reactions) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Reacciones (${reactions.length})',
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            if (counts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final entry in counts.entries)
                      Chip(label: Text('${entry.key} ${entry.value}')),
                  ],
                ),
              ),
            if (reactions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Todavía nadie reaccionó a esta historia.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in reactions)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: AppColors.midnightElevated,
                          backgroundImage: r.avatarUrl != null && r.avatarUrl!.isNotEmpty
                              ? NetworkImage(r.avatarUrl!)
                              : null,
                          child: r.avatarUrl != null && r.avatarUrl!.isNotEmpty
                              ? null
                              : Text(
                                  r.username.isNotEmpty ? r.username[0].toUpperCase() : 'U',
                                  style: const TextStyle(color: AppColors.champagneLight),
                                ),
                        ),
                        title: Text(
                          r.username,
                          style: const TextStyle(color: AppColors.textPrimary),
                        ),
                        trailing: Text(r.emoji, style: const TextStyle(fontSize: 24)),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
