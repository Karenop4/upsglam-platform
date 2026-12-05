import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/network/dio_client.dart';
import '../models/comment_model.dart';
import '../models/post_model.dart';
import '../models/story_model.dart';

/// Capa: Data (Feature: feed - Remote REST Datasource)
/// Responsabilidad: Consumo reactivo de ms-social a través del API Gateway
///   usando rutas relativas a `apiConfig.apiBaseUrl` (`/api/v1`).
class SocialRemoteDatasource {
  final DioClient dioClient;

  SocialRemoteDatasource({required this.dioClient});

  Future<List<PostModel>> getFeed({
    String? userId,
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final queryParams = <String, dynamic>{
        'limit': limit,
        'offset': offset,
      };
      if (userId != null && userId.isNotEmpty) {
        queryParams['userId'] = userId;
      }
      final response = await dioClient.client.get<dynamic>(
        '/social/posts',
        queryParameters: queryParams,
      );
      final decoded = _decodeJson(response.data);
      final data = decoded is List ? decoded : const [];
      return data
          .whereType<Map>()
          .map((e) => PostModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<PostModel> createPost({
    required String imageUrl,
    String? caption,
    String? processingRequestId,
  }) async {
    try {
      final payload = <String, dynamic>{
        'imageUrl': imageUrl,
      };
      if (caption != null && caption.trim().isNotEmpty) {
        payload['caption'] = caption.trim();
      }
      if (processingRequestId != null) {
        payload['processingRequestId'] = processingRequestId;
      }
      final response = await dioClient.client.post<dynamic>(
        '/social/posts',
        data: payload,
      );
      final decoded = _decodeJson(response.data);
      return PostModel.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<void> addLike(String postId) async {
    try {
      await dioClient.client.post<void>('/social/posts/$postId/likes');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<void> removeLike(String postId) async {
    try {
      await dioClient.client.delete<void>('/social/posts/$postId/likes');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<PostModel> updatePostCaption(String postId, String caption) async {
    try {
      final response = await dioClient.client.patch<dynamic>(
        '/social/posts/$postId',
        data: {'caption': caption},
      );
      final decoded = _decodeJson(response.data);
      return PostModel.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<void> deletePost(String postId) async {
    try {
      await dioClient.client.delete<void>('/social/posts/$postId');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<List<CommentModel>> getComments(
    String postId, {
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/social/posts/$postId/comments',
        queryParameters: {'limit': limit, 'offset': offset},
      );
      final decoded = _decodeJson(response.data);
      final data = decoded is List ? decoded : const [];
      return data
          .whereType<Map>()
          .map((e) => CommentModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<CommentModel> addComment(String postId, String content) async {
    try {
      final response = await dioClient.client.post<dynamic>(
        '/social/posts/$postId/comments',
        data: {'content': content},
      );
      final decoded = _decodeJson(response.data);
      return CommentModel.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<void> deleteComment(String commentId) async {
    try {
      await dioClient.client.delete<void>('/social/comments/$commentId');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<List<StoryModel>> getActiveStories({int limit = 50}) async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/social/stories',
        queryParameters: {'limit': limit},
      );
      final decoded = _decodeJson(response.data);
      final data = decoded is List ? decoded : const [];
      return data
          .whereType<Map>()
          .map((e) => StoryModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<StoryModel> createStory({
    required String imageUrl,
    String? caption,
    String? processingRequestId,
  }) async {
    try {
      final payload = <String, dynamic>{
        'imageUrl': imageUrl,
      };
      if (caption != null && caption.trim().isNotEmpty) {
        payload['caption'] = caption.trim();
      }
      if (processingRequestId != null) {
        payload['processingRequestId'] = processingRequestId;
      }
      final response = await dioClient.client.post<dynamic>(
        '/social/stories',
        data: payload,
      );
      final decoded = _decodeJson(response.data);
      return StoryModel.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<void> deleteStory(String storyId) async {
    try {
      await dioClient.client.delete<void>('/social/stories/$storyId');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  /// Crea o reemplaza la reacción del usuario a una historia ajena.
  Future<void> reactToStory(String storyId, String emoji) async {
    try {
      await dioClient.client.put<void>(
        '/social/stories/$storyId/reaction',
        data: {'emoji': emoji},
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Future<void> removeStoryReaction(String storyId) async {
    try {
      await dioClient.client.delete<void>('/social/stories/$storyId/reaction');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  Failure _unwrapFailure(DioException error) {
    if (error.error is Failure) {
      return error.error! as Failure;
    }
    return DioClient.mapDioError(error);
  }

  dynamic _decodeJson(dynamic raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      return jsonDecode(trimmed);
    }
    return raw;
  }
}
