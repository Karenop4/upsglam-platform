import '../../domain/entities/post_entity.dart';

/// Capa: Data (Feature: feed - Model)
/// Responsabilidad: Parseo JSON alineado con PostResponseDto de ms-social.
class PostModel extends PostEntity {
  const PostModel({
    required super.id,
    required super.userId,
    required super.authorUsername,
    super.authorAvatarUrl,
    super.processingRequestId,
    required super.imageUrl,
    super.caption,
    required super.likesCount,
    required super.commentsCount,
    required super.likedByMe,
    required super.createdAt,
    super.updatedAt,
  });

  factory PostModel.fromJson(Map<String, dynamic> json) {
    final rawUsername = (json['authorUsername'] ?? json['username']) as String?;
    return PostModel(
      id: json['id'] as String,
      userId: json['userId'] as String,
      authorUsername:
          (rawUsername != null && rawUsername.trim().isNotEmpty)
              ? rawUsername.trim()
              : 'usuario',
      authorAvatarUrl:
          (json['authorAvatarUrl'] ?? json['avatarUrl']) as String?,
      processingRequestId: json['processingRequestId'] as String?,
      imageUrl: json['imageUrl'] as String,
      caption: json['caption'] as String?,
      likesCount: (json['likesCount'] as num?)?.toInt() ?? 0,
      commentsCount: (json['commentsCount'] as num?)?.toInt() ?? 0,
      likedByMe: (json['likedByMe'] ?? json['isLikedByMe']) as bool? ?? false,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ??
              DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String)?.toLocal()
          : null,
    );
  }
}
