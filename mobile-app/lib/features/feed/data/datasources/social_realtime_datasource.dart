import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/feed_realtime_event.dart';

/// Capa: Data (Feature: feed - Realtime Event Stream)
/// Responsabilidad: Encapsula un único canal broadcast de Supabase Realtime
///   sobre `public.posts`, `public.likes` y `public.comments` con apertura
///   perezosa (onListen) y cierre garantizado (onCancel).
class SocialRealtimeDatasource {
  final SupabaseClient _client;
  late final StreamController<FeedRealtimeEvent> _controller;
  RealtimeChannel? _channel;

  SocialRealtimeDatasource(this._client) {
    _controller = StreamController<FeedRealtimeEvent>.broadcast(
      onListen: _subscribe,
      onCancel: _unsubscribe,
    );
  }

  Stream<FeedRealtimeEvent> get events => _controller.stream;

  void _subscribe() {
    if (_channel != null) return;

    _channel = _client
        .channel('public:upsglam_feed_updates')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'posts',
          callback: (payload) {
            final postId = payload.newRecord['id']?.toString();
            if (postId == null) return;
            _emit(
              PostInsertedEvent(
                postId: postId,
                userId: payload.newRecord['user_id']?.toString(),
              ),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'posts',
          callback: (payload) {
            final postId = payload.oldRecord['id']?.toString();
            if (postId == null) return;
            _emit(PostDeletedEvent(postId: postId));
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'likes',
          callback: (payload) {
            final postId = payload.newRecord['post_id']?.toString();
            if (postId == null) return;
            _emit(
              LikeChangedEvent(
                postId: postId,
                userId: payload.newRecord['user_id']?.toString(),
                isAdded: true,
              ),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'likes',
          callback: (payload) {
            final postId = payload.oldRecord['post_id']?.toString();
            if (postId == null) return;
            _emit(
              LikeChangedEvent(
                postId: postId,
                userId: payload.oldRecord['user_id']?.toString(),
                isAdded: false,
              ),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'comments',
          callback: (payload) {
            final postId = payload.newRecord['post_id']?.toString();
            if (postId == null) return;
            _emit(
              CommentInsertedEvent(
                postId: postId,
                commentId: payload.newRecord['id']?.toString(),
                userId: payload.newRecord['user_id']?.toString(),
              ),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'comments',
          callback: (payload) {
            final commentId = payload.oldRecord['id']?.toString();
            if (commentId == null) return;
            _emit(
              CommentDeletedEvent(
                commentId: commentId,
                postId: payload.oldRecord['post_id']?.toString(),
              ),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'stories',
          callback: (payload) {
            final storyId = payload.newRecord['id']?.toString();
            if (storyId == null) return;
            _emit(
              StoryInsertedEvent(
                storyId: storyId,
                userId: payload.newRecord['user_id']?.toString(),
              ),
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'stories',
          callback: (payload) {
            final storyId = payload.oldRecord['id']?.toString();
            if (storyId == null) return;
            _emit(StoryDeletedEvent(storyId: storyId));
          },
        )
        .subscribe();
  }

  void _unsubscribe() {
    final activeChannel = _channel;
    _channel = null;
    if (activeChannel != null) {
      _client.removeChannel(activeChannel);
    }
  }

  void _emit(FeedRealtimeEvent event) {
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }

  Future<void> dispose() async {
    _unsubscribe();
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}
