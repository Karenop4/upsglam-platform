import 'story_reaction_entity.dart';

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

  /// Reacción del usuario actual a esta historia (null si no reaccionó).
  final String? myReaction;

  /// Reacciones visibles por RLS: todas si es el autor; solo la propia si no.
  final List<StoryReactionEntity> reactions;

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
    this.myReaction,
    this.reactions = const [],
  });

  /// Copia con la reacción propia cambiada (o quitada con `null`).
  StoryEntity withMyReaction(String? emoji) => StoryEntity(
    id: id,
    userId: userId,
    authorUsername: authorUsername,
    authorAvatarUrl: authorAvatarUrl,
    processingRequestId: processingRequestId,
    imageUrl: imageUrl,
    caption: caption,
    createdAt: createdAt,
    expiresAt: expiresAt,
    myReaction: emoji,
    reactions: reactions,
  );

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}
