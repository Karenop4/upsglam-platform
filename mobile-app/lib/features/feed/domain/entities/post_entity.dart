/// Capa: Domain (Feature: feed - Entity)
/// Responsabilidad: Representación inmutable de una publicación social con
///   metadatos del autor y contadores de interacción. Cero imports externos.
class PostEntity {
  final String id;
  final String userId;
  final String authorUsername;
  final String? authorAvatarUrl;
  final String? processingRequestId;
  final String imageUrl;
  final String? caption;
  final int likesCount;
  final int commentsCount;
  final bool likedByMe;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const PostEntity({
    required this.id,
    required this.userId,
    required this.authorUsername,
    this.authorAvatarUrl,
    this.processingRequestId,
    required this.imageUrl,
    this.caption,
    required this.likesCount,
    required this.commentsCount,
    required this.likedByMe,
    required this.createdAt,
    this.updatedAt,
  });

  PostEntity copyWith({
    String? authorUsername,
    String? authorAvatarUrl,
    String? caption,
    int? likesCount,
    int? commentsCount,
    bool? likedByMe,
    DateTime? updatedAt,
  }) {
    return PostEntity(
      id: id,
      userId: userId,
      authorUsername: authorUsername ?? this.authorUsername,
      authorAvatarUrl: authorAvatarUrl ?? this.authorAvatarUrl,
      processingRequestId: processingRequestId,
      imageUrl: imageUrl,
      caption: caption ?? this.caption,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      likedByMe: likedByMe ?? this.likedByMe,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
