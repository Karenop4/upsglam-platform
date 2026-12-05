/// Capa: Domain (Feature: feed - Reacciones a historias)
/// Responsabilidad: Reacción con emoji a una historia de 24 h. El catálogo debe
///   coincidir con StoryReaction.CATALOG (ms-social) y con el CHECK de la
///   migración 006_story_reactions.sql.
const List<String> storyReactionCatalog = [
  '❤️',
  '😂',
  '😮',
  '😢',
  '😡',
  '👏',
  '🔥',
  '😍',
];

class StoryReactionEntity {
  final String userId;
  final String username;
  final String? avatarUrl;
  final String emoji;
  final DateTime createdAt;

  const StoryReactionEntity({
    required this.userId,
    required this.username,
    this.avatarUrl,
    required this.emoji,
    required this.createdAt,
  });
}
