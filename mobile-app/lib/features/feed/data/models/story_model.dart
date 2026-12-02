import '../../domain/entities/story_entity.dart';

/// Capa: Data (Feature: feed - Model)
/// Responsabilidad: Parseo JSON alineado con StoryResponseDto de ms-social.
class StoryModel extends StoryEntity {
  const StoryModel({
    required super.id,
    required super.userId,
    required super.authorUsername,
    super.authorAvatarUrl,
    super.processingRequestId,
    required super.imageUrl,
    super.caption,
    required super.createdAt,
    required super.expiresAt,
  });

  factory StoryModel.fromJson(Map<String, dynamic> json) {
    final rawUsername = (json['authorUsername'] ?? json['username']) as String?;
    final createdAt =
        DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ??
            DateTime.now();
    final expiresAt =
        DateTime.tryParse(json['expiresAt'] as String? ?? '')?.toLocal() ??
            createdAt.add(const Duration(hours: 24));

    return StoryModel(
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
      createdAt: createdAt,
      expiresAt: expiresAt,
    );
  }
}
