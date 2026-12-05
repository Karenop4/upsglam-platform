import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam_mobile/features/feed/domain/entities/post_entity.dart';
import 'package:upsglam_mobile/features/feed/presentation/widgets/post_card.dart';
import 'package:upsglam_mobile/features/feed/presentation/widgets/post_dialogs.dart';

final _post = PostEntity(
  id: 'p-1',
  userId: 'u-1',
  authorUsername: 'camila_foto',
  imageUrl: 'https://cdn.example.test/p-1.png',
  caption: 'Hola UPS',
  likesCount: 0,
  commentsCount: 0,
  likedByMe: false,
  createdAt: DateTime(2026, 12, 4),
);

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_horiz_rounded));
  await tester.pumpAndSettle();
}

void main() {
  group('Menú de la publicación', () {
    testWidgets(
      'un usuario que no es dueño puede descargar, pero no editar ni eliminar',
      (tester) async {
        var downloads = 0;
        await tester.pumpWidget(
          _host(
            PostCard(
              post: _post,
              isOwner: false,
              onToggleLike: () {},
              onOpenComments: () {},
              onDownload: () => downloads++,
            ),
          ),
        );

        await _openMenu(tester);
        expect(find.text('Descargar imagen'), findsOneWidget);
        expect(find.text('Editar descripción'), findsNothing);
        expect(find.text('Eliminar'), findsNothing);

        await tester.tap(find.text('Descargar imagen'));
        await tester.pumpAndSettle();
        expect(downloads, 1);
      },
    );

    testWidgets(
      'el dueño ve descargar, editar y eliminar, y cada opción llama a su acción',
      (tester) async {
        final calls = <String>[];
        await tester.pumpWidget(
          _host(
            PostCard(
              post: _post,
              isOwner: true,
              onToggleLike: () {},
              onOpenComments: () {},
              onDownload: () => calls.add('download'),
              onEditCaption: () => calls.add('edit'),
              onDeletePost: () => calls.add('delete'),
            ),
          ),
        );

        for (final entry in {
          'Descargar imagen': 'download',
          'Editar descripción': 'edit',
          'Eliminar': 'delete',
        }.entries) {
          await _openMenu(tester);
          await tester.tap(find.text(entry.key));
          await tester.pumpAndSettle();
          expect(calls.last, entry.value);
        }
        expect(calls, ['download', 'edit', 'delete']);
      },
    );
  });

  group('Doble toque en la imagen', () {
    Future<int> doubleTapImage(WidgetTester tester, PostEntity post) async {
      var likes = 0;
      await tester.pumpWidget(_host(PostCard(
        post: post,
        isOwner: false,
        onToggleLike: () => likes++,
        onOpenComments: () {},
      )));
      final image = find.byKey(const Key('post-image-p-1'));
      await tester.tap(image);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(image);
      await tester.pump(); // arranca la animación del corazón
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('double-tap-heart')), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byKey(const Key('double-tap-heart')), findsNothing);
      return likes;
    }

    testWidgets('da me gusta si la publicación no lo tenía y muestra el corazón',
        (tester) async {
      expect(await doubleTapImage(tester, _post), 1);
    });

    testWidgets('si ya tenía me gusta no lo quita (solo muestra el corazón)',
        (tester) async {
      expect(await doubleTapImage(tester, _post.copyWith(likedByMe: true, likesCount: 1)), 0);
    });
  });

  group('Diálogos compartidos de publicación', () {
    Future<T?> run<T>(
      WidgetTester tester,
      Future<T> Function(BuildContext) open,
    ) async {
      T? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await open(context),
              child: const Text('abrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return Future.value(result);
    }

    testWidgets('confirmar eliminación: Cancelar devuelve false', (
      tester,
    ) async {
      bool? result;
      await run(tester, (c) async => result = await confirmDeletePost(c));
      expect(find.text('Eliminar publicación'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('confirmar eliminación: Eliminar devuelve true', (
      tester,
    ) async {
      bool? result;
      await run(tester, (c) async => result = await confirmDeletePost(c));
      await tester.tap(find.widgetWithText(TextButton, 'Eliminar'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets(
      'editar descripción: Guardar devuelve el texto nuevo; Cancelar devuelve null',
      (tester) async {
        String? result = 'sin cambios';
        await run(
          tester,
          (c) async => result = await showEditCaptionDialog(
            c,
            initialCaption: 'Hola UPS',
          ),
        );
        expect(find.text('Hola UPS'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '  Nueva descripción  ');
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        expect(result, 'Nueva descripción');

        await tester.tap(find.text('abrir'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(result, isNull);
      },
    );
  });
}
