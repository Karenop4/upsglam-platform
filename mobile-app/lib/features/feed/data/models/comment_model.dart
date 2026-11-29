import '../../domain/entities/comment_entity.dart';

/// Capa: Data (Feature: feed - Model)
/// Responsabilidad: Parseo JSON alineado con CommentResponseDto de ms-social.
class CommentModel extends CommentEntity {
  const CommentModel({
    required super.id,
    required super.postId,
    required super.userId,
    required super.authorUsername,
    super.authorAvatarUrl,
    required super.content,
    required super.createdAt,
  });

  factory CommentModel.fromJson(Map<String, dynamic> json) {
    final rawUsername = (json['authorUsername'] ?? json['username']) as String?;
    return CommentModel(
      id: json['id'] as String,
      postId: json['postId'] as String,
      userId: json['userId'] as String,
      authorUsername:
          (rawUsername != null && rawUsername.trim().isNotEmpty)
              ? rawUsername.trim()
              : 'usuario',
      authorAvatarUrl:
          (json['authorAvatarUrl'] ?? json['avatarUrl']) as String?,
      content: json['content'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }
}
