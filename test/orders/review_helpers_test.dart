import 'dart:io';
import 'dart:math';

import 'package:cookbox_api/utils/review_helpers.dart';
import 'package:dart_frog/dart_frog.dart';
import 'package:test/test.dart';

void main() {
  const validJpegBytes = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10];
  const validPngBytes = <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
  ];
  const validWebpBytes = <int>[
    0x52,
    0x49,
    0x46,
    0x46,
    0x12,
    0x00,
    0x00,
    0x00,
    0x57,
    0x45,
    0x42,
    0x50,
  ];

  group('validateReviewJsonBody', () {
    test('menerima rating 1..5 dan komentar opsional 0..500 karakter', () {
      for (final rating in [1, 3, 5]) {
        final result = validateReviewJsonBody({
          'rating': rating,
          'comment': '   Sayurannya segar banget!   ',
        });
        expect(result.isValid, isTrue);
        expect(result.data!.rating, rating);
        expect(result.data!.comment, 'Sayurannya segar banget!');
        expect(result.data!.removePhoto, isFalse);
      }

      // Komentar kosong, spasi saja, null, tidak dikirim, pendek, dan 500 char.
      for (final okComment in [null, '', '   ', 'Enak!', 'a' * 500]) {
        final result = validateReviewJsonBody({
          'rating': 4,
          'comment': ?okComment,
        });
        expect(
          result.isValid,
          isTrue,
          reason: 'comment $okComment harus diterima',
        );
      }

      expect(
        validateReviewJsonBody({'rating': 5, 'comment': null}).data!.comment,
        '',
      );
    });

    test('menolak rating di luar 1..5 atau bukan integer', () {
      for (final badRating in [0, 6, -1, 4.5, '5', null, true]) {
        final result = validateReviewJsonBody({
          'rating': badRating,
          'comment': 'Komentar yang cukup panjang dan valid.',
        });
        expect(
          result.isValid,
          isFalse,
          reason: 'rating $badRating harus ditolak',
        );
      }
    });

    test('menolak komentar > 500 karakter atau bukan string', () {
      for (final badComment in [123, true, 'a' * 501]) {
        final result = validateReviewJsonBody({
          'rating': 5,
          'comment': badComment,
        });
        expect(
          result.isValid,
          isFalse,
          reason: 'comment $badComment harus ditolak',
        );
      }
    });

    test('mendukung removePhoto boolean dan menolak tipe selain boolean', () {
      final ok = validateReviewJsonBody({
        'rating': 5,
        'comment': 'Komentar valid untuk hapus foto.',
        'removePhoto': true,
      });
      expect(ok.isValid, isTrue);
      expect(ok.data!.removePhoto, isTrue);

      final bad = validateReviewJsonBody({
        'rating': 5,
        'comment': 'Komentar valid untuk hapus foto.',
        'removePhoto': 'true',
      });
      expect(bad.isValid, isFalse);
    });
  });

  group('validateReviewFormFields', () {
    test('menerima rating string angka 1..5, komentar valid, dan removePhoto',
        () {
      final result = validateReviewFormFields({
        'rating': ' 5 ',
        'comment': '  Bahan masak segar dan rapi!  ',
        'removePhoto': 'true',
      });

      expect(result.isValid, isTrue);
      expect(result.data!.rating, 5);
      expect(result.data!.comment, 'Bahan masak segar dan rapi!');
      expect(result.data!.removePhoto, isTrue);
    });

    test('menolak rating atau removePhoto tidak valid pada multipart', () {
      expect(
        validateReviewFormFields({
          'rating': '4.5',
          'comment': 'Komentar yang cukup panjang.',
        }).isValid,
        isFalse,
      );
      expect(
        validateReviewFormFields({
          'rating': '5',
          'comment': 'Komentar yang cukup panjang.',
          'removePhoto': 'maybe',
        }).isValid,
        isFalse,
      );
    });
  });

  group('Validasi foto & penyimpanan lokal', () {
    test('mendeteksi format JPEG, PNG, dan WEBP berdasarkan magic bytes', () {
      expect(detectImageExtension(validJpegBytes), 'jpg');
      expect(detectImageExtension(validPngBytes), 'png');
      expect(detectImageExtension(validWebpBytes), 'webp');
      expect(detectImageExtension('bukan gambar'.codeUnits), isNull);
    });

    test('validateReviewPhotoBytes menolak kosong, kebesaran, dan non-gambar',
        () {
      expect(validateReviewPhotoBytes(const []).isValid, isFalse);
      expect(
        validateReviewPhotoBytes(validPngBytes, maxBytes: 4).isValid,
        isFalse,
      );
      expect(
        validateReviewPhotoBytes('<html>fake</html>'.codeUnits).isValid,
        isFalse,
      );

      final ok = validateReviewPhotoBytes(validPngBytes);
      expect(ok.isValid, isTrue);
      expect(ok.data!.extension, 'png');
    });

    test('readUploadedFileWithLimit mengembalikan null jika melebihi batas',
        () async {
      final file = UploadedFile(
        'big.png',
        ContentType('image', 'png'),
        Stream<List<int>>.fromIterable([
          List<int>.filled(6, 1),
          List<int>.filled(6, 2),
        ]),
      );

      final result = await readUploadedFileWithLimit(file, maxBytes: 10);
      expect(result, isNull);
    });

    test(
        'saveReviewPhoto & deleteLocalReviewPhoto aman tanpa path traversal',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('cookbox_rev_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final savedUrl = await saveReviewPhoto(
        orderId: 42,
        photo: const ValidatedReviewPhoto(
          bytes: validPngBytes,
          extension: 'png',
        ),
        uploadDirPath: tempDir.path,
        now: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        random: Random(7),
      );

      expect(savedUrl, startsWith('/uploads/reviews/review_42_'));
      expect(savedUrl, endsWith('.png'));

      final savedFile = resolveLocalReviewPhotoFile(
        savedUrl,
        uploadDirPath: tempDir.path,
      );
      expect(savedFile, isNotNull);
      expect(savedFile!.existsSync(), isTrue);
      expect(savedFile.readAsBytesSync(), validPngBytes);

      // Uji perlindungan path traversal dan URL eksternal.
      expect(
        resolveLocalReviewPhotoFile(
          '/uploads/reviews/../secret.txt',
          uploadDirPath: tempDir.path,
        ),
        isNull,
      );
      expect(
        resolveLocalReviewPhotoFile(
          'https://example.com/photo.jpg',
          uploadDirPath: tempDir.path,
        ),
        isNull,
      );

      await deleteLocalReviewPhoto(savedUrl, uploadDirPath: tempDir.path);
      expect(savedFile.existsSync(), isFalse);

      // Aman dipanggil ulang meski file sudah hilang.
      await deleteLocalReviewPhoto(savedUrl, uploadDirPath: tempDir.path);
    });
  });
}
