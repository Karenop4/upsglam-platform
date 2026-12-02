/// Capa: Domain (Feature: feed - Entity)
/// Responsabilidad: Representación inmutable de una historia efímera (24h).
class StoryEntity {
  final String id;
  final String userId;
  final String authorUsername;
  final String? authorAvatarUrl;
  final String? processingRequestId;
  final String imageUrl;
  final String? caption;
  final DateTime createdAt;
  final DateTime expiresAt;

  const StoryEntity({
    required this.id,
    required this.userId,
    required this.authorUsername,
    this.authorAvatarUrl,
    this.processingRequestId,
    required this.imageUrl,
    this.caption,
    required this.createdAt,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}
