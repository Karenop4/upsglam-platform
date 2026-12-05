import 'dart:typed_data';

import '../entities/comment_entity.dart';
import '../entities/feed_realtime_event.dart';
import '../entities/post_entity.dart';
import '../entities/story_entity.dart';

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
    Uint8List? imageBytes,
    String fileExtension = 'jpg',
    String? preUploadedImageUrl,
    String? processingRequestId,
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

  Future<List<StoryEntity>> getActiveStories({int limit = 50});

  Future<StoryEntity> createStory({
    required String userId,
    Uint8List? imageBytes,
    String fileExtension = 'jpg',
    String? preUploadedImageUrl,
    String? processingRequestId,
    String? caption,
  });

  Future<void> deleteStory(String storyId);

  /// Reacciona con [emoji] (del catálogo) o quita la reacción si es `null`.
  Future<void> setStoryReaction(String storyId, String? emoji);

  /// Stream broadcast con cambios en vivo de posts, historias, likes y comentarios.
  Stream<FeedRealtimeEvent> watchFeedEvents();
}
