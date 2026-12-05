import 'dart:typed_data';

import '../../../../core/media/media_storage_service.dart';
import '../../domain/entities/comment_entity.dart';
import '../../domain/entities/feed_realtime_event.dart';
import '../../domain/entities/post_entity.dart';
import '../../domain/entities/story_entity.dart';
import '../../domain/repositories/feed_repository.dart';
import '../datasources/social_realtime_datasource.dart';
import '../datasources/social_remote_datasource.dart';

/// Capa: Data (Feature: feed - Repository Implementation)
/// Responsabilidad: Coordina el datasource REST (ms-social vía Gateway),
///   almacenamiento de medios y el datasource WebSocket (Supabase Realtime).
class FeedRepositoryImpl implements FeedRepository {
  final SocialRemoteDatasource remoteDatasource;
  final SocialRealtimeDatasource realtimeDatasource;
  final MediaStorageService mediaStorageService;

  FeedRepositoryImpl({
    required this.remoteDatasource,
    required this.realtimeDatasource,
    required this.mediaStorageService,
  });

  @override
  Future<List<PostEntity>> getFeed({
    String? userId,
    int limit = 20,
    int offset = 0,
  }) {
    return remoteDatasource.getFeed(
      userId: userId,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<PostEntity> createPost({
    required String userId,
    Uint8List? imageBytes,
    String fileExtension = 'jpg',
    String? preUploadedImageUrl,
    String? processingRequestId,
    String? caption,
  }) async {
    final String imageUrl;
    if (preUploadedImageUrl != null && preUploadedImageUrl.trim().isNotEmpty) {
      imageUrl = preUploadedImageUrl.trim();
    } else if (imageBytes != null) {
      imageUrl = await mediaStorageService.uploadImage(
        userId: userId,
        folder: 'posts',
        bytes: imageBytes,
        fileExtension: fileExtension,
      );
    } else {
      throw ArgumentError('Se requiere imageBytes o preUploadedImageUrl');
    }

    return remoteDatasource.createPost(
      imageUrl: imageUrl,
      processingRequestId: processingRequestId,
      caption: caption,
    );
  }

  @override
  Future<void> toggleLike(String postId, {required bool currentlyLiked}) {
    return currentlyLiked
        ? remoteDatasource.removeLike(postId)
        : remoteDatasource.addLike(postId);
  }

  @override
  Future<PostEntity> updatePostCaption(String postId, String caption) {
    return remoteDatasource.updatePostCaption(postId, caption);
  }

  @override
  Future<void> deletePost(String postId) {
    return remoteDatasource.deletePost(postId);
  }

  @override
  Future<List<CommentEntity>> getComments(
    String postId, {
    int limit = 50,
    int offset = 0,
  }) {
    return remoteDatasource.getComments(postId, limit: limit, offset: offset);
  }

  @override
  Future<CommentEntity> addComment(String postId, String content) {
    return remoteDatasource.addComment(postId, content);
  }

  @override
  Future<void> deleteComment(String commentId) {
    return remoteDatasource.deleteComment(commentId);
  }

  @override
  Future<List<StoryEntity>> getActiveStories({int limit = 50}) {
    return remoteDatasource.getActiveStories(limit: limit);
  }

  @override
  Future<StoryEntity> createStory({
    required String userId,
    Uint8List? imageBytes,
    String fileExtension = 'jpg',
    String? preUploadedImageUrl,
    String? processingRequestId,
    String? caption,
  }) async {
    final String imageUrl;
    if (preUploadedImageUrl != null && preUploadedImageUrl.trim().isNotEmpty) {
      imageUrl = preUploadedImageUrl.trim();
    } else if (imageBytes != null) {
      imageUrl = await mediaStorageService.uploadImage(
        userId: userId,
        folder: 'stories',
        bytes: imageBytes,
        fileExtension: fileExtension,
      );
    } else {
      throw ArgumentError('Se requiere imageBytes o preUploadedImageUrl');
    }

    return remoteDatasource.createStory(
      imageUrl: imageUrl,
      processingRequestId: processingRequestId,
      caption: caption,
    );
  }

  @override
  Future<void> deleteStory(String storyId) {
    return remoteDatasource.deleteStory(storyId);
  }

  @override
  Future<void> setStoryReaction(String storyId, String? emoji) {
    return emoji == null
        ? remoteDatasource.removeStoryReaction(storyId)
        : remoteDatasource.reactToStory(storyId, emoji);
  }

  @override
  Stream<FeedRealtimeEvent> watchFeedEvents() => realtimeDatasource.events;
}
