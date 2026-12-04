/// Capa: Domain (Feature: profile - Entity)
class UserProfileEntity {
  final String id;
  final String username;
  final String? bio;
  final String? avatarUrl;
  final int followersCount;
  final int followingCount;
  final bool followedByMe;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const UserProfileEntity({
    required this.id,
    required this.username,
    this.bio,
    this.avatarUrl,
    this.followersCount = 0,
    this.followingCount = 0,
    this.followedByMe = false,
    required this.createdAt,
    this.updatedAt,
  });

  UserProfileEntity copyWith({
    String? username,
    String? bio,
    String? avatarUrl,
    int? followersCount,
    int? followingCount,
    bool? followedByMe,
    DateTime? updatedAt,
  }) {
    return UserProfileEntity(
      id: id,
      username: username ?? this.username,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      followersCount: followersCount ?? this.followersCount,
      followingCount: followingCount ?? this.followingCount,
      followedByMe: followedByMe ?? this.followedByMe,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
