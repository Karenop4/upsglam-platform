/// Capa: Domain (Feature: feed - Realtime Events)
/// Responsabilidad: Eventos tipados emitidos por el canal de tiempo real,
///   independientes del SDK de Supabase para mantener limpia la capa Presentation.
sealed class FeedRealtimeEvent {
  const FeedRealtimeEvent();
}

final class PostInsertedEvent extends FeedRealtimeEvent {
  final String postId;
  final String? userId;

  const PostInsertedEvent({required this.postId, this.userId});
}

final class PostDeletedEvent extends FeedRealtimeEvent {
  final String postId;

  const PostDeletedEvent({required this.postId});
}

final class LikeChangedEvent extends FeedRealtimeEvent {
  final String postId;
  final String? userId;
  final bool isAdded;

  const LikeChangedEvent({
    required this.postId,
    required this.isAdded,
    this.userId,
  });
}

final class CommentInsertedEvent extends FeedRealtimeEvent {
  final String postId;
  final String? commentId;
  final String? userId;

  const CommentInsertedEvent({
    required this.postId,
    this.commentId,
    this.userId,
  });
}

final class CommentDeletedEvent extends FeedRealtimeEvent {
  final String? postId;
  final String commentId;

  const CommentDeletedEvent({required this.commentId, this.postId});
}

final class StoryInsertedEvent extends FeedRealtimeEvent {
  final String storyId;
  final String? userId;

  const StoryInsertedEvent({required this.storyId, this.userId});
}

final class StoryDeletedEvent extends FeedRealtimeEvent {
  final String storyId;

  const StoryDeletedEvent({required this.storyId});
}
