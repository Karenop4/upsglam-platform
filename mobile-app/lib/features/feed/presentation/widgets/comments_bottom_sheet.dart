import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/comment_entity.dart';
import '../../domain/entities/feed_realtime_event.dart';
import '../../domain/repositories/feed_repository.dart';
import 'post_card.dart';

/// Capa: Presentation (Feature: feed - Comments Bottom Sheet)
/// Responsabilidad: Modal interactivo para listar, enviar y eliminar comentarios
///   con actualización en tiempo real mientras permanece abierto.
class CommentsBottomSheet extends StatefulWidget {
  final String postId;
  final String currentUserId;
  final FeedRepository feedRepository;
  final ValueChanged<int> onCommentCountDelta;

  const CommentsBottomSheet({
    super.key,
    required this.postId,
    required this.currentUserId,
    required this.feedRepository,
    required this.onCommentCountDelta,
  });

  static Future<void> show(
    BuildContext context, {
    required String postId,
    required String currentUserId,
    required FeedRepository feedRepository,
    required ValueChanged<int> onCommentCountDelta,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.midnightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => CommentsBottomSheet(
        postId: postId,
        currentUserId: currentUserId,
        feedRepository: feedRepository,
        onCommentCountDelta: onCommentCountDelta,
      ),
    );
  }

  @override
  State<CommentsBottomSheet> createState() => _CommentsBottomSheetState();
}

class _CommentsBottomSheetState extends State<CommentsBottomSheet> {
  final _commentController = TextEditingController();
  StreamSubscription<FeedRealtimeEvent>? _realtimeSub;
  List<CommentEntity> _comments = const [];
  bool _isLoading = true;
  bool _isSending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadComments();
    _realtimeSub = widget.feedRepository.watchFeedEvents().listen(_onEvent);
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _commentController.dispose();
    super.dispose();
  }

  void _onEvent(FeedRealtimeEvent event) {
    if (!mounted) return;
    if (event is CommentInsertedEvent &&
        event.postId == widget.postId &&
        event.userId != widget.currentUserId) {
      _loadComments(silent: true);
    } else if (event is CommentDeletedEvent) {
      final before = _comments.length;
      final updated =
          _comments.where((c) => c.id != event.commentId).toList();
      if (updated.length != before) {
        setState(() => _comments = updated);
      }
    }
  }

  Future<void> _loadComments({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final items = await widget.feedRepository.getComments(widget.postId);
      if (!mounted) return;
      setState(() {
        _comments = items;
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
        _error = 'No se pudieron cargar los comentarios.';
        _isLoading = false;
      });
    }
  }

  Future<void> _sendComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() => _isSending = true);
    try {
      final created = await widget.feedRepository.addComment(
        widget.postId,
        text,
      );
      if (!mounted) return;
      _commentController.clear();
      setState(() => _comments = [..._comments, created]);
      widget.onCommentCountDelta(1);
    } on Failure catch (failure) {
      if (!mounted) return;
      _showError(failure.message);
    } catch (_) {
      if (!mounted) return;
      _showError('No se pudo publicar el comentario.');
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _deleteComment(CommentEntity comment) async {
    final previous = _comments;
    setState(() {
      _comments = _comments.where((c) => c.id != comment.id).toList();
    });
    widget.onCommentCountDelta(-1);

    try {
      await widget.feedRepository.deleteComment(comment.id);
    } on Failure catch (failure) {
      if (!mounted) return;
      setState(() => _comments = previous);
      widget.onCommentCountDelta(1);
      _showError(failure.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _comments = previous);
      widget.onCommentCountDelta(1);
      _showError('No se pudo eliminar el comentario.');
    }
  }

  void _showError(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomPadding = media.viewInsets.bottom > 0
        ? media.viewInsets.bottom
        : media.viewPadding.bottom;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: SizedBox(
        height: media.size.height * 0.72,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderSubtle,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Comentarios',
                style: textTheme.titleMedium,
              ),
            ),
            const Divider(height: 1, color: AppColors.borderDefault),
            Expanded(
              child: _buildBody(textTheme),
            ),
            const Divider(height: 1, color: AppColors.borderDefault),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 14),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentController,
                      enabled: !_isSending,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendComment(),
                      maxLength: 500,
                      buildCounter: (
                        context, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) =>
                          null,
                      decoration: const InputDecoration(
                        hintText: 'Añade un comentario...',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.gold,
                      foregroundColor: AppColors.midnightDeep,
                    ),
                    onPressed: _isSending ? null : _sendComment,
                    icon: _isSending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.midnightDeep,
                            ),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(TextTheme textTheme) {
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
                onPressed: _loadComments,
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (_comments.isEmpty) {
      return Center(
        child: Text(
          'Sé el primero en comentar esta foto',
          style: textTheme.bodySmall,
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _comments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final comment = _comments[index];
        final isMine = comment.userId == widget.currentUserId;
        final initial = comment.authorUsername.isNotEmpty
            ? comment.authorUsername[0].toUpperCase()
            : 'U';

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: AppColors.midnightElevated,
              child: Text(
                initial,
                style: const TextStyle(
                  color: AppColors.champagneLight,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '@${comment.authorUsername}',
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.champagneLight,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatRelativeTime(comment.createdAt),
                        style: textTheme.bodySmall?.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(comment.content, style: textTheme.bodyMedium),
                ],
              ),
            ),
            if (isMine)
              IconButton(
                tooltip: 'Eliminar comentario',
                iconSize: 18,
                color: AppColors.textMuted,
                onPressed: () => _deleteComment(comment),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
          ],
        );
      },
    );
  }
}
