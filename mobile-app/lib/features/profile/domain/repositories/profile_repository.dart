import 'dart:typed_data';

import '../entities/user_profile_entity.dart';

/// Capa: Domain (Feature: profile - Repository Contract)
abstract class ProfileRepository {
  Future<UserProfileEntity> getMyProfile();

  Future<UserProfileEntity> getProfileById(String profileId);

  Future<List<UserProfileEntity>> searchProfiles(
    String query, {
    int limit = 20,
  });

  Future<UserProfileEntity> updateMyProfile({
    String? username,
    String? bio,
    String? avatarUrl,
  });

  Future<UserProfileEntity> uploadAndSetAvatar({
    required String userId,
    required Uint8List bytes,
    required String fileExtension,
  });

  Future<void> followUser(String profileId);

  Future<void> unfollowUser(String profileId);

  Future<List<UserProfileEntity>> getFollowers(
    String profileId, {
    int limit = 20,
    int offset = 0,
  });

  Future<List<UserProfileEntity>> getFollowing(
    String profileId, {
    int limit = 20,
    int offset = 0,
  });
}
