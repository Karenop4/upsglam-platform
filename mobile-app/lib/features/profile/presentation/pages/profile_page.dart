import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/config/api_settings_page.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/media/image_downloader.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/brand_widgets.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../../../feed/domain/entities/post_entity.dart';
import '../../../feed/domain/repositories/feed_repository.dart';
import '../../../feed/presentation/pages/create_post_page.dart';
import '../../../feed/presentation/widgets/comments_bottom_sheet.dart';
import '../../../feed/presentation/widgets/post_card.dart';
import '../../../feed/presentation/widgets/post_dialogs.dart';
import '../../../studio/domain/repositories/processing_repository.dart';
import '../../domain/entities/user_profile_entity.dart';
import '../../domain/repositories/profile_repository.dart';
import '../widgets/follow_list_bottom_sheet.dart';
import 'profile_history_page.dart';

/// Capa: Presentation (Feature: profile - Profile Page)
/// Responsabilidad: Muestra el perfil propio (con edición de avatar, bio,
///   subida de fotos, ajustes y logout) o el perfil público de otro usuario.
class ProfilePage extends StatefulWidget {
  final String profileId;
  final String currentUserId;
  final ProfileRepository profileRepository;
  final FeedRepository feedRepository;
  final ProcessingRepository processingRepository;
  final AuthRepository? authRepository;
  final ApiConfig? apiConfig;
  final VoidCallback? onSocialChanged;

  const ProfilePage({
    super.key,
    required this.profileId,
    required this.currentUserId,
    required this.profileRepository,
    required this.feedRepository,
    required this.processingRepository,
    this.authRepository,
    this.apiConfig,
    this.onSocialChanged,
  });

  bool get isMe => profileId == currentUserId;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _picker = ImagePicker();

  UserProfileEntity? _profile;
  List<PostEntity> _posts = const [];
  bool _isLoading = true;
  bool _isUploadingAvatar = false;
  bool _isTogglingFollow = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = _profile == null;
      _error = null;
    });
    try {
      final profileFuture = widget.isMe
          ? widget.profileRepository.getMyProfile()
          : widget.profileRepository.getProfileById(widget.profileId);
      final profile = await profileFuture;
      List<PostEntity> posts = const [];
      try {
        posts = await widget.feedRepository.getFeed(
          userId: widget.profileId,
          limit: 30,
        );
      } catch (_) {
        posts = const [];
      }
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _posts = posts;
        _isLoading = false;
      });
    } on Failure catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = failure.message;
        _isLoading = false;
      });
    } catch (e, st) {
      debugPrint('ProfilePage._loadData error: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = kDebugMode
            ? 'No se pudo cargar el perfil: $e'
            : 'No se pudo cargar el perfil.';
        _isLoading = false;
      });
    }
  }

  Future<void> _changeAvatar() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: AppColors.midnightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(
                  Icons.camera_alt_outlined,
                  color: AppColors.champagneLight,
                ),
                title: const Text('Tomar foto de perfil'),
                onTap: () => Navigator.of(context).pop(ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(
                  Icons.photo_library_outlined,
                  color: AppColors.champagneLight,
                ),
                title: const Text('Elegir de la galería'),
                onTap: () => Navigator.of(context).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;

      setState(() => _isUploadingAvatar = true);
      final bytes = await picked.readAsBytes();
      final parts = picked.name.split('.');
      final ext = parts.length > 1 ? parts.last : 'jpg';

      final updated = await widget.profileRepository.uploadAndSetAvatar(
        userId: widget.currentUserId,
        bytes: bytes,
        fileExtension: ext,
      );
      if (!mounted) return;
      setState(() => _profile = updated);
      widget.onSocialChanged?.call();
      _showSnackBar('Foto de perfil actualizada', isError: false);
    } on Failure catch (failure) {
      if (!mounted) return;
      _showSnackBar(failure.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      _showSnackBar('No se pudo actualizar la foto de perfil.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
      }
    }
  }

  Future<void> _toggleFollow() async {
    final profile = _profile;
    if (profile == null || widget.isMe || _isTogglingFollow) return;

    final wasFollowing = profile.followedByMe;
    final nextCount =
        (profile.followersCount + (wasFollowing ? -1 : 1)).clamp(0, 1 << 30);

    setState(() {
      _isTogglingFollow = true;
      _profile = profile.copyWith(
        followedByMe: !wasFollowing,
        followersCount: nextCount,
      );
    });

    try {
      if (wasFollowing) {
        await widget.profileRepository.unfollowUser(profile.id);
      } else {
        await widget.profileRepository.followUser(profile.id);
      }
      widget.onSocialChanged?.call();
    } on Failure catch (failure) {
      if (!mounted) return;
      setState(() => _profile = profile);
      _showSnackBar(failure.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _profile = profile);
      _showSnackBar('No se pudo actualizar el seguimiento.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isTogglingFollow = false);
      }
    }
  }

  void _openFollowList({required bool isFollowers}) {
    FollowListBottomSheet.show(
      context,
      profileId: widget.profileId,
      currentUserId: widget.currentUserId,
      isFollowers: isFollowers,
      profileRepository: widget.profileRepository,
      feedRepository: widget.feedRepository,
      processingRepository: widget.processingRepository,
      onSocialChanged: () {
        widget.onSocialChanged?.call();
        _loadData();
      },
    );
  }

  Future<void> _editProfile() async {
    final profile = _profile;
    if (profile == null) return;

    final result = await showDialog<({String username, String bio})>(
      context: context,
      builder: (_) => _EditProfileDialog(
        initialProfile: profile,
        onChangeAvatar: () async {
          await _changeAvatar();
          return _profile;
        },
      ),
    );

    if (result == null || !mounted) return;

    try {
      final updated = await widget.profileRepository.updateMyProfile(
        username: result.username.isEmpty ? null : result.username,
        bio: result.bio,
      );
      if (!mounted) return;
      setState(() => _profile = updated);
      widget.onSocialChanged?.call();
      _showSnackBar('Perfil actualizado', isError: false);
    } on Failure catch (failure) {
      if (!mounted) return;
      _showSnackBar(failure.message, isError: true);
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
      setState(() => _posts = [created, ..._posts]);
      _showSnackBar('Publicación subida con éxito', isError: false);
    }
  }

  void _openPostDetail(PostEntity initialPost) {
    var currentPost = initialPost;
    var isTogglingLike = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.midnightDeep,
      builder: (_) => StatefulBuilder(
        builder: (modalContext, setModalState) {
          final navBarBottom = MediaQuery.of(modalContext).viewPadding.bottom;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(0, 12, 0, 20 + navBarBottom),
            child: PostCard(
              post: currentPost,
              isOwner: currentPost.userId == widget.currentUserId,
              onToggleLike: () async {
                if (isTogglingLike) return;
                final previous = currentPost;
                final wasLiked = previous.likedByMe;
                final optimistic = previous.copyWith(
                  likedByMe: !wasLiked,
                  likesCount:
                      (previous.likesCount + (wasLiked ? -1 : 1)).clamp(0, 1 << 30),
                );

                isTogglingLike = true;
                setModalState(() => currentPost = optimistic);
                if (mounted) {
                  setState(() {
                    _posts = _posts
                        .map((p) => p.id == optimistic.id ? optimistic : p)
                        .toList();
                  });
                }

                try {
                  await widget.feedRepository.toggleLike(
                    previous.id,
                    currentlyLiked: wasLiked,
                  );
                } on Failure catch (failure) {
                  if (modalContext.mounted) {
                    setModalState(() => currentPost = previous);
                  }
                  if (mounted) {
                    setState(() {
                      _posts = _posts
                          .map((p) => p.id == previous.id ? previous : p)
                          .toList();
                    });
                    _showSnackBar(failure.message, isError: true);
                  }
                } catch (_) {
                  if (modalContext.mounted) {
                    setModalState(() => currentPost = previous);
                  }
                  if (mounted) {
                    setState(() {
                      _posts = _posts
                          .map((p) => p.id == previous.id ? previous : p)
                          .toList();
                    });
                    _showSnackBar(
                      'No se pudo actualizar tu me gusta.',
                      isError: true,
                    );
                  }
                } finally {
                  isTogglingLike = false;
                }
              },
              onOpenComments: () {
                CommentsBottomSheet.show(
                  context,
                  postId: currentPost.id,
                  currentUserId: widget.currentUserId,
                  feedRepository: widget.feedRepository,
                  onCommentCountDelta: (delta) {
                    final updated = currentPost.copyWith(
                      commentsCount:
                          (currentPost.commentsCount + delta).clamp(0, 1 << 30),
                    );
                    if (modalContext.mounted) {
                      setModalState(() => currentPost = updated);
                    }
                    if (mounted) {
                      setState(() {
                        _posts = _posts
                            .map((p) => p.id == updated.id ? updated : p)
                            .toList();
                      });
                    }
                  },
                );
              },
              onDownload: () => _downloadPost(currentPost),
              onEditCaption: () async {
                final newCaption = await showEditCaptionDialog(
                  modalContext,
                  initialCaption: currentPost.caption ?? '',
                );
                if (newCaption == null) return;
                try {
                  final updated = await widget.feedRepository.updatePostCaption(
                    currentPost.id,
                    newCaption,
                  );
                  if (modalContext.mounted) {
                    setModalState(() => currentPost = updated);
                  }
                  if (!mounted) return;
                  setState(() {
                    _posts = _posts
                        .map((p) => p.id == updated.id ? updated : p)
                        .toList();
                  });
                  _showSnackBar('Descripción actualizada', isError: false);
                } on Failure catch (failure) {
                  if (!mounted) return;
                  _showSnackBar(failure.message, isError: true);
                }
              },
              onDeletePost: () async {
                final confirmed = await confirmDeletePost(modalContext);
                if (!confirmed || !modalContext.mounted) return;
                Navigator.of(modalContext).pop();
                try {
                  await widget.feedRepository.deletePost(currentPost.id);
                  if (!mounted) return;
                  setState(
                    () => _posts =
                        _posts.where((p) => p.id != currentPost.id).toList(),
                  );
                  _showSnackBar('Publicación eliminada', isError: false);
                } on Failure catch (failure) {
                  if (!mounted) return;
                  _showSnackBar(failure.message, isError: true);
                }
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _downloadPost(PostEntity post) async {
    _showSnackBar('Descargando imagen...', isError: false);
    try {
      final message = await downloadImage(
        post.imageUrl,
        fileName: imageFileNameFor(post.id, post.imageUrl),
      );
      if (!mounted) return;
      _showSnackBar(message, isError: false);
    } on Failure catch (failure) {
      if (!mounted) return;
      _showSnackBar(failure.message, isError: true);
    }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _profile != null ? '@${_profile!.username}' : (widget.isMe ? 'Mi Perfil' : 'Perfil'),
        ),
        actions: [
          if (widget.isMe)
            IconButton(
              tooltip: 'Historial GPU',
              icon: const Icon(Icons.memory_rounded),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProfileHistoryPage(
                      processingRepository: widget.processingRepository,
                    ),
                  ),
                );
              },
            ),
          if (widget.isMe && widget.apiConfig != null)
            IconButton(
              tooltip: 'Configuración de API',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ApiSettingsPage(apiConfig: widget.apiConfig!),
                  ),
                );
              },
            ),
          if (widget.isMe && widget.authRepository != null)
            IconButton(
              tooltip: 'Cerrar sesión',
              icon: const Icon(Icons.logout_rounded),
              onPressed: () => widget.authRepository!.signOut(),
            ),
        ],
      ),
      body: UpsGlamBackdrop(
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final textTheme = Theme.of(context).textTheme;

    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.gold),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ViewfinderCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, style: textTheme.bodyMedium, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                GoldGradientButton(
                  label: 'Reintentar',
                  onPressed: _loadData,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final profile = _profile!;
    final hasAvatar =
        profile.avatarUrl != null && profile.avatarUrl!.trim().isNotEmpty;
    final initial = profile.username.isNotEmpty
        ? profile.username[0].toUpperCase()
        : 'U';

    return RefreshIndicator(
      color: AppColors.gold,
      backgroundColor: AppColors.midnightSurface,
      onRefresh: _loadData,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              child: Column(
                children: [
                  GestureDetector(
                    onTap: widget.isMe && !_isUploadingAvatar
                        ? _changeAvatar
                        : null,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: AppGradients.goldButton,
                          ),
                          child: CircleAvatar(
                            radius: 46,
                            backgroundColor: AppColors.midnightElevated,
                            backgroundImage: hasAvatar
                                ? NetworkImage(profile.avatarUrl!)
                                : null,
                            child: _isUploadingAvatar
                                ? const CircularProgressIndicator(
                                    color: AppColors.gold,
                                  )
                                : (hasAvatar
                                    ? null
                                    : Text(
                                        initial,
                                        style: const TextStyle(
                                          color: AppColors.champagneLight,
                                          fontSize: 30,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      )),
                          ),
                        ),
                        if (widget.isMe)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                gradient: AppGradients.goldButton,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.midnightDeep,
                                  width: 2,
                                ),
                              ),
                              child: const Icon(
                                Icons.camera_alt_rounded,
                                size: 16,
                                color: AppColors.midnightDeep,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('@${profile.username}', style: textTheme.headlineSmall),
                  if (profile.bio != null && profile.bio!.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      profile.bio!.trim(),
                      style: textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ] else if (widget.isMe) ...[
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: _editProfile,
                      child: Text(
                        'Añade una biografía',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _StatCounter(
                        count: _posts.length,
                        label: 'Publicaciones',
                      ),
                      _StatCounter(
                        count: profile.followersCount,
                        label: 'Seguidores',
                        onTap: () => _openFollowList(isFollowers: true),
                      ),
                      _StatCounter(
                        count: profile.followingCount,
                        label: 'Siguiendo',
                        onTap: () => _openFollowList(isFollowers: false),
                      ),
                    ],
                  ),
                  if (widget.isMe) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _editProfile,
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Editar perfil'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GoldGradientButton(
                            label: 'Subir foto',
                            icon: Icons.add_a_photo_outlined,
                            onPressed: _openCreatePost,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: profile.followedByMe
                          ? OutlinedButton.icon(
                              onPressed:
                                  _isTogglingFollow ? null : _toggleFollow,
                              icon: const Icon(
                                Icons.person_remove_outlined,
                                size: 18,
                              ),
                              label: const Text('Siguiendo'),
                            )
                          : GoldGradientButton(
                              label: 'Seguir',
                              icon: Icons.person_add_alt_1_rounded,
                              isLoading: _isTogglingFollow,
                              onPressed:
                                  _isTogglingFollow ? null : _toggleFollow,
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: Divider(height: 1, color: AppColors.borderSubtle),
          ),
          if (_posts.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.borderSubtle,
                            width: 1.5,
                          ),
                        ),
                        child: const Icon(
                          Icons.camera_alt_outlined,
                          size: 32,
                          color: AppColors.champagneLight,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        widget.isMe
                            ? 'Aún no tienes publicaciones'
                            : 'Sin publicaciones todavía',
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.isMe
                            ? 'Comparte tu primera foto con cámara o galería.'
                            : 'Cuando este usuario publique fotos aparecerán aquí.',
                        style: textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.all(3),
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final post = _posts[index];
                    return GestureDetector(
                      onTap: () => _openPostDetail(post),
                      child: Image.network(
                        post.imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          color: AppColors.midnightElevated,
                          child: const Icon(
                            Icons.broken_image_outlined,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    );
                  },
                  childCount: _posts.length,
                ),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 3,
                  mainAxisSpacing: 3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatCounter extends StatelessWidget {
  final int count;
  final String label;
  final VoidCallback? onTap;

  const _StatCounter({
    required this.count,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.champagneLight,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: content,
    );
  }
}

class _EditProfileDialog extends StatefulWidget {
  final UserProfileEntity initialProfile;
  final Future<UserProfileEntity?> Function() onChangeAvatar;

  const _EditProfileDialog({
    required this.initialProfile,
    required this.onChangeAvatar,
  });

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _bioCtrl;
  late UserProfileEntity _current;
  bool _isUploading = false;

  @override
  void initState() {
    super.initState();
    _current = widget.initialProfile;
    _usernameCtrl = TextEditingController(text: _current.username);
    _bioCtrl = TextEditingController(text: _current.bio ?? '');
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleChangeAvatar() async {
    if (_isUploading) return;
    setState(() => _isUploading = true);
    try {
      final updated = await widget.onChangeAvatar();
      if (mounted && updated != null) {
        setState(() => _current = updated);
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasAvatar =
        _current.avatarUrl != null && _current.avatarUrl!.trim().isNotEmpty;
    final initial = _current.username.isNotEmpty
        ? _current.username[0].toUpperCase()
        : 'U';

    return AlertDialog(
      backgroundColor: AppColors.midnightSurface,
      title: const Text('Editar perfil'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: _isUploading ? null : _handleChangeAvatar,
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: AppColors.midnightElevated,
                        backgroundImage: hasAvatar
                            ? NetworkImage(_current.avatarUrl!)
                            : null,
                        child: _isUploading
                            ? const CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: AppColors.gold,
                              )
                            : (hasAvatar
                                ? null
                                : Text(
                                    initial,
                                    style: const TextStyle(
                                      color: AppColors.champagneLight,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  )),
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            gradient: AppGradients.goldButton,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.midnightSurface,
                              width: 2,
                            ),
                          ),
                          child: const Icon(
                            Icons.camera_alt_rounded,
                            size: 13,
                            color: AppColors.midnightDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _isUploading
                        ? 'Subiendo foto...'
                        : 'Cambiar foto de perfil',
                    style: const TextStyle(
                      color: AppColors.champagneLight,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _usernameCtrl,
              decoration: const InputDecoration(
                labelText: 'Username',
                prefixIcon: Icon(Icons.alternate_email_rounded),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _bioCtrl,
              maxLines: 3,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Biografía',
                hintText: 'Cuéntales algo sobre ti...',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop((
            username: _usernameCtrl.text.trim(),
            bio: _bioCtrl.text.trim(),
          )),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
