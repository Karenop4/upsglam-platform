import 'dart:typed_data';

import '../entities/comment_entity.dart';
import '../entities/feed_realtime_event.dart';
import '../entities/post_entity.dart';

/// Capa: Domain (Feature: feed - Repository Contract)
/// Responsabilidad: Contrato puro para operaciones del feed, interacciones y
///   suscripción a eventos en tiempo real.
abstract class FeedRepository {
  Future<List<PostEntity>> getFeed({
    String? userId,
    int limit = 20,
    int offset = 0,
  });

  Future<PostEntity> createPost({
    required String userId,
    required Uint8List imageBytes,
    required String fileExtension,
    String? caption,
  });

  Future<void> toggleLike(String postId, {required bool currentlyLiked});

  Future<PostEntity> updatePostCaption(String postId, String caption);

  Future<void> deletePost(String postId);

  Future<List<CommentEntity>> getComments(
    String postId, {
    int limit = 50,
    int offset = 0,
  });

  Future<CommentEntity> addComment(String postId, String content);

  Future<void> deleteComment(String commentId);

  /// Stream broadcast con cambios en vivo de posts, likes y comentarios.
  Stream<FeedRealtimeEvent> watchFeedEvents();
}
