/// Capa: Domain (Feature: profile - Entity)
class UserProfileEntity {
  final String id;
  final String username;
  final String? bio;
  final String? avatarUrl;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const UserProfileEntity({
    required this.id,
    required this.username,
    this.bio,
    this.avatarUrl,
    required this.createdAt,
    this.updatedAt,
  });

  UserProfileEntity copyWith({
    String? username,
    String? bio,
    String? avatarUrl,
    DateTime? updatedAt,
  }) {
    return UserProfileEntity(
      id: id,
      username: username ?? this.username,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
