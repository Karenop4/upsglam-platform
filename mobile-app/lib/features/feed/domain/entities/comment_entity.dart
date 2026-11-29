/// Capa: Domain (Feature: feed - Entity)
/// Responsabilidad: Representación inmutable de un comentario en una publicación.
class CommentEntity {
  final String id;
  final String postId;
  final String userId;
  final String authorUsername;
  final String? authorAvatarUrl;
  final String content;
  final DateTime createdAt;

  const CommentEntity({
    required this.id,
    required this.postId,
    required this.userId,
    required this.authorUsername,
    this.authorAvatarUrl,
    required this.content,
    required this.createdAt,
  });
}
