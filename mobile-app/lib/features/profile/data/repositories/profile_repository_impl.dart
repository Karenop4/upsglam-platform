import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/media/media_storage_service.dart';
import '../../../../core/network/dio_client.dart';
import '../../domain/entities/user_profile_entity.dart';
import '../../domain/repositories/profile_repository.dart';
import '../models/user_profile_model.dart';

/// Capa: Data (Feature: profile - Repository Implementation)
class ProfileRepositoryImpl implements ProfileRepository {
  final DioClient dioClient;
  final MediaStorageService mediaStorageService;

  ProfileRepositoryImpl({
    required this.dioClient,
    required this.mediaStorageService,
  });

  @override
  Future<UserProfileEntity> getMyProfile() async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/social/profile/me',
      );
      final decoded = _decodeJson(response.data);
      return UserProfileModel.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  @override
  Future<UserProfileEntity> getProfileById(String profileId) async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/social/profile/$profileId',
      );
      final decoded = _decodeJson(response.data);
      return UserProfileModel.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  @override
  Future<List<UserProfileEntity>> searchProfiles(
    String query, {
    int limit = 20,
  }) async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/social/profile/search',
        queryParameters: {'q': query.trim(), 'limit': limit},
      );
      final decoded = _decodeJson(response.data);
      final data = decoded is List ? decoded : const [];
      return data
          .whereType<Map>()
          .map((e) => UserProfileModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  @override
  Future<UserProfileEntity> updateMyProfile({
    String? username,
    String? bio,
    String? avatarUrl,
  }) async {
    final payload = <String, dynamic>{};
    if (username != null) payload['username'] = username;
    if (bio != null) payload['bio'] = bio;
    if (avatarUrl != null) payload['avatarUrl'] = avatarUrl;

    try {
      final response = await dioClient.client.patch<dynamic>(
        '/social/profile/me',
        data: payload,
      );
      final decoded = _decodeJson(response.data);
      return UserProfileModel.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  @override
  Future<UserProfileEntity> uploadAndSetAvatar({
    required String userId,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    final publicUrl = await mediaStorageService.uploadImage(
      userId: userId,
      folder: 'avatars',
      bytes: bytes,
      fileExtension: fileExtension,
    );
    return updateMyProfile(avatarUrl: publicUrl);
  }

  @override
  Future<void> followUser(String profileId) async {
    try {
      await dioClient.client.post<void>('/social/profile/$profileId/follow');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  @override
  Future<void> unfollowUser(String profileId) async {
    try {
      await dioClient.client.delete<void>('/social/profile/$profileId/follow');
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  @override
  Future<List<UserProfileEntity>> getFollowers(
    String profileId, {
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/social/profile/$profileId/followers',
        queryParameters: {'limit': limit, 'offset': offset},
      );
      final decoded = _decodeJson(response.data);
      final data = decoded is List ? decoded : const [];
      return data
          .whereType<Map>()
          .map((e) => UserProfileModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } on DioException catch (e) {
      throw _unwrapFailure(e);
    }
  }

  @override
  Future<List<UserProfileEntity>> getFollowing(
    String profileId, {
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final response = await dioClient.client.get<dynamic>(
        '/social/profile/$profileId/following',
        queryParameters: {'limit': limit, 'offset': offset},
      );
      final decoded = _decodeJson(response.data);
      final data = decoded is List ? decoded : const [];
      return data
          .whereType<Map>()
          .map((e) => UserProfileModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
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
