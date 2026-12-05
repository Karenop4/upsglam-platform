import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upsglam_mobile/core/config/api_config.dart';
import 'package:upsglam_mobile/core/errors/failures.dart';
import 'package:upsglam_mobile/core/network/dio_client.dart';
import 'package:upsglam_mobile/core/widgets/brand_widgets.dart';
import 'package:upsglam_mobile/features/auth/domain/repositories/auth_repository.dart';
import 'package:upsglam_mobile/features/feed/data/models/comment_model.dart';
import 'package:upsglam_mobile/features/feed/data/models/post_model.dart';
import 'package:upsglam_mobile/features/feed/data/models/story_model.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/comment_entity.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/feed_realtime_event.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/post_entity.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/story_entity.dart';
import 'package:upsglam_mobile/features/feed/domain/repositories/feed_repository.dart';
import 'package:upsglam_mobile/features/profile/data/models/user_profile_model.dart';
import 'package:upsglam_mobile/features/profile/domain/entities/user_profile_entity.dart';
import 'package:upsglam_mobile/features/profile/domain/repositories/profile_repository.dart';
import 'package:upsglam_mobile/features/studio/domain/entities/filter_option.dart';
import 'package:upsglam_mobile/features/studio/domain/entities/processing_job_entity.dart';
import 'package:upsglam_mobile/features/studio/domain/repositories/processing_repository.dart';
import 'package:upsglam_mobile/main.dart';

class _FakeAuthRepository implements AuthRepository {
  final _controller = StreamController<String?>.broadcast();
  String? _userId;

  @override
  String? get currentUserId => _userId;

  @override
  Stream<String?> get authStateChanges => _controller.stream;

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    _userId = 'user-123';
    _controller.add(_userId);
  }

  @override
  Future<void> signUp({
    required String email,
    required String password,
    required String username,
  }) async {
    _userId = 'user-456';
    _controller.add(_userId);
  }

  @override
  Future<void> signOut() async {
    _userId = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

class _FakeProfileRepository implements ProfileRepository {
  UserProfileEntity myProfile = UserProfileEntity(
    id: 'user-123',
    username: 'camila_foto',
    bio: 'Fotografía nocturna',
    createdAt: DateTime(2026, 11, 29),
  );

  @override
  Future<UserProfileEntity> getMyProfile() async => myProfile;

  @override
  Future<UserProfileEntity> getProfileById(String profileId) async => myProfile;

  @override
  Future<List<UserProfileEntity>> searchProfiles(
    String query, {
    int limit = 20,
  }) async {
    return [myProfile];
  }

  @override
  Future<UserProfileEntity> updateMyProfile({
    String? username,
    String? bio,
    String? avatarUrl,
  }) async {
    myProfile = myProfile.copyWith(
      username: username,
      bio: bio,
      avatarUrl: avatarUrl,
    );
    return myProfile;
  }

  @override
  Future<UserProfileEntity> uploadAndSetAvatar({
    required String userId,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    myProfile = myProfile.copyWith(avatarUrl: 'https://cdn.example.com/a.jpg');
    return myProfile;
  }

  @override
  Future<void> followUser(String profileId) async {}

  @override
  Future<void> unfollowUser(String profileId) async {}

  @override
  Future<List<UserProfileEntity>> getFollowers(
    String profileId, {
    int limit = 20,
    int offset = 0,
  }) async =>
      const [];

  @override
  Future<List<UserProfileEntity>> getFollowing(
    String profileId, {
    int limit = 20,
    int offset = 0,
  }) async =>
      const [];
}

class _FakeProcessingRepository implements ProcessingRepository {
  @override
  Future<List<FilterOption>> getFilters() async => const [
        FilterOption(
          code: 'MEDIA',
          displayName: 'Media',
          description: 'Box blur',
          kind: 'CONVOLUTION',
        ),
      ];

  @override
  Future<ProcessingJobEntity> processImage({
    required Uint8List imageBytes,
    required String fileExtension,
    required String filterCode,
    int? kernelSize,
    double? intensity,
  }) async {
    return ProcessingJobEntity(
      id: 'job-1',
      userId: 'user-123',
      filterCode: filterCode,
      status: 'COMPLETED',
      processedImageUrl: 'https://cdn.example.com/processed.png',
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<List<ProcessingJobEntity>> getHistory({
    int limit = 20,
    int offset = 0,
  }) async =>
      const [];
}

class _FakeFeedRepository implements FeedRepository {
  final _events = StreamController<FeedRealtimeEvent>.broadcast();
  List<PostEntity> posts = const [];

  @override
  Future<List<PostEntity>> getFeed({
    String? userId,
    int limit = 20,
    int offset = 0,
  }) async {
    return offset == 0 ? posts : const [];
  }

  @override
  Future<PostEntity> createPost({
    required String userId,
    Uint8List? imageBytes,
    String fileExtension = 'jpg',
    String? preUploadedImageUrl,
    String? processingRequestId,
    String? caption,
  }) async {
    return PostEntity(
      id: 'p-new',
      userId: userId,
      authorUsername: 'camila_foto',
      processingRequestId: processingRequestId,
      imageUrl: preUploadedImageUrl ?? 'https://cdn.example.com/new.jpg',
      caption: caption,
      likesCount: 0,
      commentsCount: 0,
      likedByMe: false,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> toggleLike(String postId, {required bool currentlyLiked}) async {}

  @override
  Future<PostEntity> updatePostCaption(String postId, String caption) async {
    final target = posts.firstWhere((p) => p.id == postId);
    return target.copyWith(caption: caption);
  }

  @override
  Future<void> deletePost(String postId) async {}

  final storyReactions = <String, String?>{};

  @override
  Future<void> setStoryReaction(String storyId, String? emoji) async {
    storyReactions[storyId] = emoji;
  }

  @override
  Future<List<CommentEntity>> getComments(
    String postId, {
    int limit = 50,
    int offset = 0,
  }) async {
    return const [];
  }

  @override
  Future<CommentEntity> addComment(String postId, String content) async {
    return CommentEntity(
      id: 'c-1',
      postId: postId,
      userId: 'user-123',
      authorUsername: 'camila_foto',
      content: content,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> deleteComment(String commentId) async {}

  @override
  Future<List<StoryEntity>> getActiveStories({int limit = 50}) async =>
      const [];

  @override
  Future<StoryEntity> createStory({
    required String userId,
    Uint8List? imageBytes,
    String fileExtension = 'jpg',
    String? preUploadedImageUrl,
    String? processingRequestId,
    String? caption,
  }) async {
    final now = DateTime.now();
    return StoryEntity(
      id: 's-new',
      userId: userId,
      authorUsername: 'camila_foto',
      processingRequestId: processingRequestId,
      imageUrl: preUploadedImageUrl ?? 'https://cdn.example.com/story.jpg',
      caption: caption,
      createdAt: now,
      expiresAt: now.add(const Duration(hours: 24)),
    );
  }

  @override
  Future<void> deleteStory(String storyId) async {}

  @override
  Stream<FeedRealtimeEvent> watchFeedEvents() => _events.stream;

  Future<void> dispose() => _events.close();
}

void main() {
  group('ApiConfig', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('normalizes trailing slashes and /api/v1 suffix', () async {
      final config = ApiConfig();
      await config.init();
      expect(config.baseUrl, ApiConfig.defaultBaseUrl);
      expect(config.apiBaseUrl, '${ApiConfig.defaultBaseUrl}/api/v1');
      expect(config.healthUrl, '${ApiConfig.defaultBaseUrl}/actuator/health');

      await config.setBaseUrl('  http://192.168.1.20:8080/api/v1///  ');
      expect(config.baseUrl, 'http://192.168.1.20:8080');
      expect(config.apiBaseUrl, 'http://192.168.1.20:8080/api/v1');
    });

    test('rejects invalid URLs', () async {
      final config = ApiConfig();
      expect(
        () => config.setBaseUrl('192.168.1.20:8080'),
        throwsArgumentError,
      );
      expect(
        () => config.setBaseUrl('ftp://192.168.1.20:8080'),
        throwsArgumentError,
      );
    });
  });

  group('DioClient.mapDioError', () {
    final request = RequestOptions(path: '/social/posts');

    test('maps status codes to domain failures', () {
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 401),
          ),
        ),
        isA<UnauthorizedFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 413),
          ),
        ),
        isA<PayloadTooLargeFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 429),
          ),
        ),
        isA<QueueFullFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 503),
          ),
        ),
        isA<GpuUnavailableFailure>(),
      );
      expect(
        DioClient.mapDioError(
          DioException(
            requestOptions: request,
            type: DioExceptionType.receiveTimeout,
          ),
        ),
        isA<TimeoutFailure>(),
      );
    });
  });

  group('Feed JSON models', () {
    test('parses ms-social PostResponseDto and CommentResponseDto', () {
      final post = PostModel.fromJson({
        'id': 'p-1',
        'userId': 'u-1',
        'authorUsername': 'camila_foto',
        'authorAvatarUrl': null,
        'processingRequestId': 'req-1',
        'imageUrl': 'https://cdn.example.com/pic.jpg',
        'caption': 'Noche en Cuenca',
        'likesCount': 12,
        'commentsCount': 3,
        'likedByMe': true,
        'createdAt': '2026-11-29T12:00:00Z',
        'updatedAt': '2026-11-29T12:00:00Z',
      });

      expect(post.authorUsername, 'camila_foto');
      expect(post.likesCount, 12);
      expect(post.commentsCount, 3);
      expect(post.likedByMe, isTrue);

      final comment = CommentModel.fromJson({
        'id': 'c-1',
        'postId': 'p-1',
        'userId': 'u-2',
        'authorUsername': 'mateo',
        'content': 'Gran filtro!',
        'createdAt': '2026-11-29T12:05:00Z',
      });

      expect(comment.authorUsername, 'mateo');
      expect(comment.content, 'Gran filtro!');

      final story = StoryModel.fromJson({
        'id': 's-1',
        'userId': 'u-1',
        'authorUsername': 'camila_foto',
        'authorAvatarUrl': null,
        'processingRequestId': 'req-1',
        'imageUrl': 'https://cdn.example.com/story.jpg',
        'caption': 'Hola UPS!',
        'createdAt': '2026-11-29T12:00:00Z',
        'expiresAt': '2026-11-30T12:00:00Z',
      });

      expect(story.authorUsername, 'camila_foto');
      expect(story.caption, 'Hola UPS!');

      final profile = UserProfileModel.fromJson({
        'id': 'u-1',
        'username': 'camila_foto',
        'bio': 'Fotografía',
        'avatarUrl': 'https://cdn.example.com/a.jpg',
        'followersCount': 15,
        'followingCount': 8,
        'followedByMe': true,
        'createdAt': '2026-11-29T12:00:00Z',
      });

      expect(profile.followersCount, 15);
      expect(profile.followingCount, 8);
      expect(profile.followedByMe, isTrue);
    });
  });

  group('UpsGlamApp auth and HomeShell flow', () {
    testWidgets('navigates Feed (Stories), Buscar, Perfil and logs out', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final apiConfig = ApiConfig();
      await apiConfig.init();
      final authRepo = _FakeAuthRepository();
      final profileRepo = _FakeProfileRepository();
      final processingRepo = _FakeProcessingRepository();
      final feedRepo = _FakeFeedRepository();
      addTearDown(() async {
        await authRepo.dispose();
        await feedRepo.dispose();
      });

      final dioClient = DioClient(
        apiConfig: apiConfig,
        tokenProvider: () => null,
      );

      await tester.pumpWidget(
        UpsGlamApp(
          apiConfig: apiConfig,
          dioClient: dioClient,
          authRepository: authRepo,
          profileRepository: profileRepo,
          processingRepository: processingRepo,
          feedRepository: feedRepo,
        ),
      );

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'dev@ups.edu.ec',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'secret123',
      );
      await tester.tap(
        find.widgetWithText(GoldGradientButton, 'Iniciar sesión'),
      );
      await tester.pumpAndSettle();

      // Feed con barra de historias ("Tu historia") y sin pestaña Studio
      expect(find.text('Tu historia'), findsOneWidget);
      expect(find.text('Studio'), findsNothing);

      // Pestaña Buscar
      await tester.tap(find.text('Buscar'));
      await tester.pumpAndSettle();
      expect(find.text('Buscar personas'), findsOneWidget);

      // Pestaña Perfil y Cerrar sesión
      await tester.tap(find.text('Perfil'));
      await tester.pumpAndSettle();
      expect(find.text('Subir foto'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.logout_rounded));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(GoldGradientButton, 'Iniciar sesión'),
        findsOneWidget,
      );
    });
  });
}
