import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/config/api_settings_page.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand_widgets.dart';
import '../../../profile/domain/entities/user_profile_entity.dart';
import '../../../profile/domain/repositories/profile_repository.dart';
import '../../../studio/domain/repositories/processing_repository.dart';
import '../../domain/entities/feed_realtime_event.dart';
import '../../domain/entities/post_entity.dart';
import '../../domain/entities/story_entity.dart';
import '../../domain/repositories/feed_repository.dart';
import '../widgets/comments_bottom_sheet.dart';
import '../widgets/post_card.dart';
import '../widgets/stories_bar.dart';
import 'create_post_page.dart';
import 'story_viewer_page.dart';

/// Capa: Presentation (Feature: feed - Feed Page)
/// Responsabilidad: Feed cronológico con barra superior tipo Historias,
///   creación de publicaciones, pull-to-refresh, paginación infinita,
///   likes optimistas y suscripción desacoplada a eventos Realtime.
class FeedPage extends StatefulWidget {
  final FeedRepository feedRepository;
  final ProfileRepository profileRepository;
  final ProcessingRepository processingRepository;
  final String currentUserId;
  final ApiConfig apiConfig;
  final Listenable? storiesRefreshListenable;

  const FeedPage({
    super.key,
    required this.feedRepository,
    required this.profileRepository,
    required this.processingRepository,
    required this.currentUserId,
    required this.apiConfig,
    this.storiesRefreshListenable,
  });

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  static const _pageSize = 20;

  final _scrollController = ScrollController();
  final _likingPostIds = <String>{};
  StreamSubscription<FeedRealtimeEvent>? _realtimeSub;

  List<PostEntity> _posts = const [];
  UserProfileEntity? _myProfile;
  List<StoryEntity> _stories = const [];
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _hasNewPostsBanner = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    widget.storiesRefreshListenable?.addListener(_loadStories);
    _loadFeed(refresh: true);
    _loadStories();
    _realtimeSub = widget.feedRepository.watchFeedEvents().listen(_onRealtimeEvent);
  }

  @override
  void dispose() {
    widget.storiesRefreshListenable?.removeListener(_loadStories);
    _realtimeSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadStories() async {
    UserProfileEntity? myProfile = _myProfile;
    List<StoryEntity> stories = _stories;

    try {
      myProfile = await widget.profileRepository.getMyProfile();
    } catch (_) {
      // Mantiene el perfil en memoria si falla.
    }

    try {
      stories = await widget.feedRepository.getActiveStories(limit: 50);
    } catch (_) {
      // Las historias son complementarias; no bloquean el feed principal.
    }

    if (!mounted) return;
    setState(() {
      _myProfile = myProfile;
      _stories = stories;
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore || !_hasMore) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 300) {
      _loadFeed(refresh: false);
    }
  }

  void _onRealtimeEvent(FeedRealtimeEvent event) {
    if (!mounted) return;
    switch (event) {
      case PostInsertedEvent():
        final nearTop =
            !_scrollController.hasClients || _scrollController.offset < 120;
        if (nearTop) {
          _loadFeed(refresh: true, silent: true);
        } else {
          setState(() => _hasNewPostsBanner = true);
        }
      case PostDeletedEvent(:final postId):
        setState(() {
          _posts = _posts.where((p) => p.id != postId).toList();
        });
      case LikeChangedEvent(:final postId, :final userId, :final isAdded):
        if (userId == widget.currentUserId) return;
        _updatePost(postId, (post) {
          final nextCount =
              (post.likesCount + (isAdded ? 1 : -1)).clamp(0, 1 << 30);
          return post.copyWith(likesCount: nextCount);
        });
      case CommentInsertedEvent(:final postId, :final userId):
        if (userId == widget.currentUserId) return;
        _updatePost(
          postId,
          (post) => post.copyWith(commentsCount: post.commentsCount + 1),
        );
      case CommentDeletedEvent(:final postId):
        if (postId == null) return;
        _updatePost(
          postId,
          (post) => post.copyWith(
            commentsCount: (post.commentsCount - 1).clamp(0, 1 << 30),
          ),
        );
      case StoryInsertedEvent():
        _loadStories();
      case StoryDeletedEvent(:final storyId):
        setState(() {
          _stories = _stories.where((s) => s.id != storyId).toList();
        });
    }
  }

  void _updatePost(String postId, PostEntity Function(PostEntity) updater) {
    final index = _posts.indexWhere((p) => p.id == postId);
    if (index == -1) return;
    final updated = List<PostEntity>.from(_posts);
    updated[index] = updater(updated[index]);
    setState(() => _posts = updated);
  }

  Future<void> _loadFeed({required bool refresh, bool silent = false}) async {
    if (refresh) {
      if (!silent) {
        setState(() {
          _isInitialLoading = _posts.isEmpty;
          _error = null;
          _hasNewPostsBanner = false;
        });
      } else {
        setState(() => _hasNewPostsBanner = false);
      }
    } else {
      if (_isLoadingMore || !_hasMore) return;
      setState(() => _isLoadingMore = true);
    }

    final offset = refresh ? 0 : _posts.length;
    try {
      final fetched = await widget.feedRepository.getFeed(
        limit: _pageSize,
        offset: offset,
      );
      if (!mounted) return;
      setState(() {
        _posts = refresh ? fetched : [..._posts, ...fetched];
        _hasMore = fetched.length >= _pageSize;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
    } on Failure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isInitialLoading = false;
        _isLoadingMore = false;
        if (_posts.isEmpty) {
          _error = failure.message;
        } else {
          _showSnackBar(failure.message, isError: true);
        }
      });
    } catch (e, st) {
      debugPrint('FeedPage._loadFeed error: $e\n$st');
      if (!mounted) return;
      setState(() {
        _isInitialLoading = false;
        _isLoadingMore = false;
        if (_posts.isEmpty) {
          _error = kDebugMode
              ? 'No se pudo cargar el feed: $e'
              : 'No se pudo cargar el feed.';
        } else {
          _showSnackBar('No se pudo actualizar el feed.', isError: true);
        }
      });
    }
  }

  Future<void> _openCreatePost() async {
    final created = await CreatePostPage.open(
      context,
      currentUserId: widget.currentUserId,
      feedRepository: widget.feedRepository,
      processingRepository: widget.processingRepository,
    );
    if (created != null && mounted) {
      setState(() {
        _posts = [created, ..._posts.where((p) => p.id != created.id)];
      });
      _showSnackBar('Publicación compartida en el feed', isError: false);
    }
  }

  Future<void> _openCreateStory() async {
    final created = await CreatePostPage.openStory(
      context,
      currentUserId: widget.currentUserId,
      feedRepository: widget.feedRepository,
      processingRepository: widget.processingRepository,
    );
    if (created != null && mounted) {
      setState(() {
        _stories = [created, ..._stories.where((s) => s.id != created.id)];
      });
      _showSnackBar('Historia compartida por 24 horas', isError: false);
    }
  }

  void _openStoryViewer(List<StoryEntity> stories) {
    StoryViewerPage.open(
      context,
      stories: stories,
      currentUserId: widget.currentUserId,
      onDeleteStory: _deleteStory,
    );
  }

  Future<void> _deleteStory(StoryEntity story) async {
    try {
      await widget.feedRepository.deleteStory(story.id);
      if (!mounted) return;
      setState(() {
        _stories = _stories.where((s) => s.id != story.id).toList();
      });
      _showSnackBar('Historia eliminada', isError: false);
    } on Failure catch (failure) {
      if (!mounted) return;
      _showSnackBar(failure.message, isError: true);
      rethrow;
    }
  }

  Future<void> _toggleLike(PostEntity post) async {
    if (_likingPostIds.contains(post.id)) return;
    _likingPostIds.add(post.id);

    final currentlyLiked = post.likedByMe;
    final optimisticCount =
        (post.likesCount + (currentlyLiked ? -1 : 1)).clamp(0, 1 << 30);

    _updatePost(
      post.id,
      (p) => p.copyWith(likedByMe: !currentlyLiked, likesCount: optimisticCount),
    );

    try {
      await widget.feedRepository.toggleLike(
        post.id,
        currentlyLiked: currentlyLiked,
      );
    } on Failure catch (failure) {
      if (!mounted) return;
      _updatePost(
        post.id,
        (p) => p.copyWith(
          likedByMe: currentlyLiked,
          likesCount: post.likesCount,
        ),
      );
      _showSnackBar(failure.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      _updatePost(
        post.id,
        (p) => p.copyWith(
          likedByMe: currentlyLiked,
          likesCount: post.likesCount,
        ),
      );
      _showSnackBar('No se pudo actualizar tu me gusta.', isError: true);
    } finally {
      _likingPostIds.remove(post.id);
    }
  }

  Future<void> _editCaption(PostEntity post) async {
    final newCaption = await showDialog<String>(
      context: context,
      builder: (_) => _EditCaptionDialog(initialCaption: post.caption ?? ''),
    );

    if (newCaption == null || !mounted) return;

    try {
      final updated = await widget.feedRepository.updatePostCaption(
        post.id,
        newCaption,
      );
      if (!mounted) return;
      _updatePost(post.id, (_) => updated);
      _showSnackBar('Descripción actualizada', isError: false);
    } on Failure catch (failure) {
      if (!mounted) return;
      _showSnackBar(failure.message, isError: true);
    }
  }

  Future<void> _deletePost(PostEntity post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.midnightSurface,
        title: const Text('Eliminar publicación'),
        content: const Text('¿Seguro que deseas eliminar esta foto del feed?'),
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
    if (confirmed != true || !mounted) return;

    final previous = _posts;
    setState(() => _posts = _posts.where((p) => p.id != post.id).toList());

    try {
      await widget.feedRepository.deletePost(post.id);
      if (!mounted) return;
      _showSnackBar('Publicación eliminada', isError: false);
    } on Failure catch (failure) {
      if (!mounted) return;
      setState(() => _posts = previous);
      _showSnackBar(failure.message, isError: true);
    }
  }

  void _openComments(PostEntity post) {
    CommentsBottomSheet.show(
      context,
      postId: post.id,
      currentUserId: widget.currentUserId,
      feedRepository: widget.feedRepository,
      onCommentCountDelta: (delta) {
        if (!mounted) return;
        _updatePost(
          post.id,
          (p) => p.copyWith(
            commentsCount: (p.commentsCount + delta).clamp(0, 1 << 30),
          ),
        );
      },
    );
  }

  void _scrollToTopAndRefresh() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
    _loadFeed(refresh: true);
    _loadStories();
  }

  void _showSnackBar(String message, {required bool isError}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  Widget _buildStoriesHeader() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        StoriesBar(
          currentProfile: _myProfile,
          activeStories: _stories,
          onCreateStory: _openCreateStory,
          onOpenStories: _openStoryViewer,
        ),
        const Divider(height: 1, color: AppColors.borderSubtle),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Row(
          children: [
            UpsGlamLogoBadge(size: 32),
            SizedBox(width: 10),
            Text('UPSGlam'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Nueva publicación',
            icon: const Icon(
              Icons.add_box_outlined,
              color: AppColors.champagneLight,
            ),
            onPressed: _openCreatePost,
          ),
          IconButton(
            tooltip: 'Configuración de API',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ApiSettingsPage(apiConfig: widget.apiConfig),
                ),
              );
            },
          ),
        ],
      ),
      body: UpsGlamBackdrop(
        child: Stack(
          children: [
            _buildFeedContent(),
            if (_hasNewPostsBanner)
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.gold,
                      foregroundColor: AppColors.midnightDeep,
                      elevation: 6,
                    ),
                    onPressed: _scrollToTopAndRefresh,
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    label: const Text(
                      'Nuevas publicaciones',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedContent() {
    final textTheme = Theme.of(context).textTheme;

    if (_isInitialLoading) {
      return Column(
        children: [
          _buildStoriesHeader(),
          const Expanded(
            child: Center(
              child: CircularProgressIndicator(color: AppColors.gold),
            ),
          ),
        ],
      );
    }

    if (_error != null) {
      return RefreshIndicator(
        color: AppColors.gold,
        backgroundColor: AppColors.midnightSurface,
        onRefresh: () async {
          await Future.wait([
            _loadFeed(refresh: true),
            _loadStories(),
          ]);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _buildStoriesHeader(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
              child: ViewfinderCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.cloud_off_rounded,
                      size: 42,
                      color: AppColors.gold,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    GoldGradientButton(
                      label: 'Reintentar',
                      onPressed: () {
                        _loadFeed(refresh: true);
                        _loadStories();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_posts.isEmpty) {
      return RefreshIndicator(
        color: AppColors.gold,
        backgroundColor: AppColors.midnightSurface,
        onRefresh: () async {
          await Future.wait([
            _loadFeed(refresh: true),
            _loadStories(),
          ]);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _buildStoriesHeader(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
              child: ViewfinderCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.photo_camera_outlined,
                      size: 46,
                      color: AppColors.champagneLight,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Aún no hay publicaciones',
                      style: textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Toca "Tu historia" o el botón + para compartir la primera foto en UPSGlam.',
                      style: textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    GoldGradientButton(
                      label: 'Subir primera foto',
                      icon: Icons.add_a_photo_outlined,
                      onPressed: _openCreatePost,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.gold,
      backgroundColor: AppColors.midnightSurface,
      onRefresh: () async {
        await Future.wait([
          _loadFeed(refresh: true),
          _loadStories(),
        ]);
      },
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: 1 + _posts.length + (_isLoadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildStoriesHeader();
          }

          final postIndex = index - 1;
          if (postIndex >= _posts.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: AppColors.gold,
                ),
              ),
            );
          }

          final post = _posts[postIndex];
          return PostCard(
            post: post,
            isOwner: post.userId == widget.currentUserId,
            onToggleLike: () => _toggleLike(post),
            onOpenComments: () => _openComments(post),
            onEditCaption: () => _editCaption(post),
            onDeletePost: () => _deletePost(post),
          );
        },
      ),
    );
  }
}

class _EditCaptionDialog extends StatefulWidget {
  final String initialCaption;

  const _EditCaptionDialog({required this.initialCaption});

  @override
  State<_EditCaptionDialog> createState() => _EditCaptionDialogState();
}

class _EditCaptionDialogState extends State<_EditCaptionDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialCaption);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.midnightSurface,
      title: const Text('Editar descripción'),
      content: TextField(
        controller: _controller,
        maxLines: 3,
        maxLength: 1000,
        decoration: const InputDecoration(
          hintText: 'Escribe una descripción...',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
