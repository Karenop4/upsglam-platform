import '../../domain/entities/user_profile_entity.dart';

class UserProfileModel extends UserProfileEntity {
  const UserProfileModel({
    required super.id,
    required super.username,
    super.bio,
    super.avatarUrl,
    super.followersCount = 0,
    super.followingCount = 0,
    super.followedByMe = false,
    required super.createdAt,
    super.updatedAt,
  });

  factory UserProfileModel.fromJson(Map<String, dynamic> json) {
    final rawUsername = json['username']?.toString().trim();
    final rawBio = json['bio']?.toString();
    final rawAvatar = json['avatarUrl']?.toString();
    final rawCreated = json['createdAt']?.toString();
    final rawUpdated = json['updatedAt']?.toString();

    return UserProfileModel(
      id: json['id']?.toString() ?? '',
      username: (rawUsername != null && rawUsername.isNotEmpty)
          ? rawUsername
          : 'usuario',
      bio: (rawBio != null && rawBio.trim().isNotEmpty) ? rawBio : null,
      avatarUrl:
          (rawAvatar != null && rawAvatar.trim().isNotEmpty) ? rawAvatar : null,
      followersCount: (json['followersCount'] as num?)?.toInt() ?? 0,
      followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
      followedByMe: json['followedByMe'] as bool? ?? false,
      createdAt:
          (rawCreated != null ? DateTime.tryParse(rawCreated)?.toLocal() : null) ??
              DateTime.now(),
      updatedAt:
          rawUpdated != null ? DateTime.tryParse(rawUpdated)?.toLocal() : null,
    );
  }
}
