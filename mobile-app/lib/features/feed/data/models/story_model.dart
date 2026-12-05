import '../../domain/entities/story_entity.dart';
import '../../domain/entities/story_reaction_entity.dart';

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
    super.myReaction,
    super.reactions,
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
      myReaction: json['myReaction'] as String?,
      reactions: (json['reactions'] is List ? json['reactions'] as List : const [])
          .whereType<Map>()
          .map((r) => StoryReactionEntity(
                userId: r['userId'] as String? ?? '',
                username: (r['username'] as String?)?.trim().isNotEmpty == true
                    ? (r['username'] as String).trim()
                    : 'usuario',
                avatarUrl: r['avatarUrl'] as String?,
                emoji: r['emoji'] as String? ?? '',
                createdAt:
                    DateTime.tryParse(r['createdAt'] as String? ?? '')?.toLocal() ??
                        createdAt,
              ))
          .where((r) => r.emoji.isNotEmpty)
          .toList(),
    );
  }
}
