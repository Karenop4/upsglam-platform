import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam_mobile/features/feed/data/models/story_model.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/story_reaction_entity.dart';

void main() {
  test('StoryModel lee myReaction y la lista de reacciones de ms-social', () {
    final story = StoryModel.fromJson({
      'id': 's-1',
      'userId': 'u-1',
      'authorUsername': 'camila_foto',
      'imageUrl': 'https://cdn.example.com/s.png',
      'createdAt': '2026-12-04T12:00:00Z',
      'expiresAt': '2026-12-05T12:00:00Z',
      'myReaction': '🔥',
      'reactions': [
        {
          'userId': 'u-2',
          'username': 'mateo',
          'avatarUrl': null,
          'emoji': '😂',
          'createdAt': '2026-12-04T12:05:00Z',
        },
      ],
    });

    expect(story.myReaction, '🔥');
    expect(story.reactions, hasLength(1));
    expect(story.reactions.single.username, 'mateo');
    expect(story.reactions.single.emoji, '😂');
  });

  test('sin reacciones: myReaction es null y la lista está vacía', () {
    final story = StoryModel.fromJson({
      'id': 's-1',
      'userId': 'u-1',
      'authorUsername': 'camila_foto',
      'imageUrl': 'https://cdn.example.com/s.png',
      'createdAt': '2026-12-04T12:00:00Z',
      'expiresAt': '2026-12-05T12:00:00Z',
    });

    expect(story.myReaction, isNull);
    expect(story.reactions, isEmpty);
  });

  test('withMyReaction cambia o quita la reacción propia sin tocar lo demás', () {
    final story = StoryModel.fromJson({
      'id': 's-1',
      'userId': 'u-1',
      'authorUsername': 'camila_foto',
      'imageUrl': 'https://cdn.example.com/s.png',
      'createdAt': '2026-12-04T12:00:00Z',
      'expiresAt': '2026-12-05T12:00:00Z',
      'myReaction': '❤️',
    });

    final changed = story.withMyReaction('😮');
    expect(changed.myReaction, '😮');
    expect(changed.id, 's-1');
    expect(story.withMyReaction(null).myReaction, isNull);
  });

  test('el catálogo coincide con el del backend', () {
    expect(storyReactionCatalog, ['❤️', '😂', '😮', '😢', '😡', '👏', '🔥', '😍']);
  });
}
