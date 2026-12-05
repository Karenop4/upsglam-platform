import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam_mobile/core/media/image_downloader.dart';

void main() {
  group('imageFileNameFor', () {
    test('usa el id de la publicación y la extensión de la URL', () {
      expect(
        imageFileNameFor(
          'p-1',
          'https://x.supabase.co/storage/v1/object/public/upsglam-images/u/processed/j.png',
        ),
        'upsglam_p-1.png',
      );
      expect(
        imageFileNameFor('p-2', 'https://cdn.test/a/b/foto.JPG?token=abc'),
        'upsglam_p-2.jpg',
      );
    });

    test('usa png si la extensión no es una imagen conocida', () {
      expect(
        imageFileNameFor('p-3', 'https://cdn.test/descarga'),
        'upsglam_p-3.png',
      );
      expect(
        imageFileNameFor('p-4', 'https://cdn.test/x.exe'),
        'upsglam_p-4.png',
      );
    });

    test('elimina caracteres peligrosos del id', () {
      expect(
        imageFileNameFor('../../etc', 'https://cdn.test/a.png'),
        'upsglam_etc.png',
      );
    });
  });
}
