import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/story_entity.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/story_reaction_entity.dart';
import 'package:upsglam_mobile/features/feed/presentation/pages/story_viewer_page.dart';

/// Imagen cuya carga termina solo cuando el test lo decide.
class _ControlledImage extends ImageProvider<_ControlledImage> {
  _ControlledImage(this.completer);
  final Completer<ImageInfo> completer;

  @override
  Future<_ControlledImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_ControlledImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(completer.future);
}

StoryEntity _story(String id, String userId, String username,
        {String? myReaction, List<StoryReactionEntity> reactions = const []}) =>
    StoryEntity(
      id: id,
      userId: userId,
      authorUsername: username,
      imageUrl: 'https://cdn.example.test/$id.png',
      createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
      expiresAt: DateTime.now().add(const Duration(hours: 23)),
      myReaction: myReaction,
      reactions: reactions,
    );

class _Harness {
  final Map<String, Completer<ImageInfo>> loads = {};
  final List<(String, String?)> reactions = [];

  Future<void> open(WidgetTester tester, List<StoryEntity> stories,
      {String currentUserId = 'me'}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => StoryViewerPage(
              stories: stories,
              currentUserId: currentUserId,
              imageProviderFor: (url) =>
                  _ControlledImage(loads.putIfAbsent(url, Completer<ImageInfo>.new)),
              onReact: (story, emoji) async => reactions.add((story.id, emoji)),
            ),
          )),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    // No pumpAndSettle: el indicador de carga gira mientras la imagen carga.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> finishLoading(WidgetTester tester, String storyId) async {
    final image = await tester.runAsync(() => createTestImage(width: 2, height: 2));
    loads
        .putIfAbsent('https://cdn.example.test/$storyId.png', Completer<ImageInfo>.new)
        .complete(ImageInfo(image: image!));
    await tester.pump();
    await tester.pump();
  }
}

double _currentProgress(WidgetTester tester, int index) =>
    tester.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .elementAt(index)
        .value!;

void main() {
  testWidgets('el tiempo de la historia no corre hasta que la imagen termina de cargar',
      (tester) async {
    final h = _Harness();
    await h.open(tester, [_story('s1', 'u1', 'camila'), _story('s2', 'u2', 'mateo')]);

    await tester.pump(const Duration(seconds: 10));
    expect(find.text('camila'), findsOneWidget, reason: 'sigue en la primera historia');
    expect(_currentProgress(tester, 0), 0);

    await h.finishLoading(tester, 's1');
    await tester.pump(StoryViewerPage.storyDuration ~/ 2);
    expect(_currentProgress(tester, 0), closeTo(0.5, 0.05));

    await tester.pump(StoryViewerPage.storyDuration ~/ 2 + const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('mateo'), findsOneWidget, reason: 'pasó a la segunda al terminar');
  });

  testWidgets(
      'con animaciones reducidas en el sistema la historia sigue durando el tiempo completo',
      (tester) async {
    // Windows/Edge con "efectos de animación" desactivados: Flutter acelera
    // 20x las animaciones normales. La barra de progreso es un temporizador y
    // no debe acelerarse.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final h = _Harness();
    await h.open(tester, [_story('s1', 'u1', 'camila'), _story('s2', 'u2', 'mateo')]);
    await h.finishLoading(tester, 's1');

    await tester.pump(StoryViewerPage.storyDuration ~/ 3);
    expect(find.text('camila'), findsOneWidget, reason: 'no debe haber avanzado');
    expect(_currentProgress(tester, 0), closeTo(1 / 3, 0.05));

    await tester.pump(StoryViewerPage.storyDuration);
    await tester.pump();
    expect(find.text('mateo'), findsOneWidget);
  });

  testWidgets('mantener presionado pausa la historia y oculta la interfaz', (tester) async {
    final h = _Harness();
    await h.open(tester, [_story('s1', 'u1', 'camila'), _story('s2', 'u2', 'mateo')]);
    await h.finishLoading(tester, 's1');
    await tester.pump(const Duration(seconds: 1));

    final gesture = await tester.startGesture(tester.getCenter(find.byType(StoryViewerPage)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    final paused = _currentProgress(tester, 0);
    expect(
      tester.widget<AnimatedOpacity>(find.byKey(const Key('story-overlay'))).opacity,
      0,
    );

    await tester.pump(const Duration(seconds: 20));
    expect(find.text('camila'), findsOneWidget);
    expect(_currentProgress(tester, 0), paused);

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<AnimatedOpacity>(find.byKey(const Key('story-overlay'))).opacity,
      1,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(_currentProgress(tester, 0), greaterThan(paused));
  });

  testWidgets('tocar a la derecha avanza y a la izquierda regresa', (tester) async {
    final h = _Harness();
    await h.open(tester, [_story('s1', 'u1', 'camila'), _story('s2', 'u2', 'mateo')]);
    final size = tester.getSize(find.byType(StoryViewerPage));

    await tester.tapAt(Offset(size.width * 0.85, size.height / 2));
    await tester.pump();
    expect(find.text('mateo'), findsOneWidget);

    await tester.tapAt(Offset(size.width * 0.1, size.height / 2));
    await tester.pump();
    expect(find.text('camila'), findsOneWidget);
  });

  testWidgets('en una historia ajena se reacciona con el catálogo y se quita con otro toque',
      (tester) async {
    final h = _Harness();
    await h.open(tester, [_story('s1', 'u1', 'camila')]);

    for (final emoji in storyReactionCatalog) {
      expect(find.text(emoji), findsOneWidget, reason: 'muestra $emoji');
    }
    expect(find.textContaining('reacciones'), findsNothing);

    await tester.tap(find.text('🔥'));
    // Un cuadro arranca la animación central de la reacción, el siguiente la
    // completa y el último la retira del árbol.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();
    expect(h.reactions.last, ('s1', '🔥'));

    await tester.tap(find.text('🔥'));
    await tester.pump(const Duration(milliseconds: 800));
    expect(h.reactions.last, ('s1', null));
  });

  testWidgets('en una historia propia se ve quién reaccionó, sin barra de reacciones',
      (tester) async {
    final h = _Harness();
    final mine = _story('s1', 'me', 'yo', reactions: [
      StoryReactionEntity(userId: 'u2', username: 'mateo', emoji: '😂', createdAt: DateTime.now()),
      StoryReactionEntity(userId: 'u3', username: 'ana', emoji: '❤️', createdAt: DateTime.now()),
    ]);
    await h.open(tester, [mine]);

    expect(find.text('🔥'), findsNothing);
    await tester.tap(find.text('2 reacciones'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('mateo'), findsOneWidget);
    expect(find.text('ana'), findsOneWidget);
    expect(find.text('😂'), findsOneWidget);
  });
}
