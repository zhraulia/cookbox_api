import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/review_helpers.dart';
import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mysql_client/mysql_client.dart';
import 'package:test/test.dart';

import '../../routes/orders/[id]/review.dart' as route;

class _MockRequestContext extends Mock implements RequestContext {}

class _MockDatabase extends Mock implements Database {}

class _MockResultSet extends Mock implements IResultSet {}

class _MockResultSetRow extends Mock implements ResultSetRow {}

IResultSet _rowsResult(List<Map<String, String?>> rows) {
  final result = _MockResultSet();
  final mockRows = rows.map((map) {
    final row = _MockResultSetRow();
    when(row.assoc).thenReturn(map);
    when(() => row.colByName(any())).thenAnswer(
      (inv) => map[inv.positionalArguments.first as String],
    );
    return row;
  }).toList();
  when(() => result.rows).thenReturn(mockRows);
  return result;
}

IResultSet _mutationResult({int affectedRows = 1, int lastInsertId = 10}) {
  final result = _MockResultSet();
  when(() => result.affectedRows).thenReturn(BigInt.from(affectedRows));
  when(() => result.lastInsertID).thenReturn(BigInt.from(lastInsertId));
  when(() => result.rows).thenReturn(const []);
  return result;
}

List<int> _buildMultipartBody({
  required String boundary,
  required Map<String, String> fields,
  String? fileFieldName,
  String? fileName,
  String? fileContentType,
  List<int>? fileBytes,
}) {
  final bytes = <int>[];
  void addStr(String s) => bytes.addAll(utf8.encode(s));

  for (final entry in fields.entries) {
    addStr('--$boundary\r\n');
    addStr('Content-Disposition: form-data; name="${entry.key}"\r\n\r\n');
    addStr('${entry.value}\r\n');
  }

  if (fileFieldName != null && fileName != null && fileBytes != null) {
    addStr('--$boundary\r\n');
    addStr(
      'Content-Disposition: form-data; '
      'name="$fileFieldName"; filename="$fileName"\r\n',
    );
    addStr('Content-Type: ${fileContentType ?? 'image/png'}\r\n\r\n');
    bytes.addAll(fileBytes);
    addStr('\r\n');
  }

  addStr('--$boundary--\r\n');
  return bytes;
}

void main() {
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

  late _MockRequestContext context;
  late _MockDatabase db;

  setUp(() {
    context = _MockRequestContext();
    db = _MockDatabase();
    when(() => context.read<AuthUser>()).thenReturn(const AuthUser('1'));
    when(() => context.read<Database>()).thenReturn(db);
  });

  group('Route /orders/{id}/review', () {
    test('GET mengembalikan 405 Method Not Allowed', () async {
      when(() => context.request).thenReturn(
        Request.get(Uri.parse('http://localhost/orders/CKB-90214/review')),
      );

      final response = await route.onRequest(context, 'CKB-90214');
      expect(response.statusCode, HttpStatus.methodNotAllowed);
    });

    test('POST menolak pesanan yang belum selesai dengan 422', () async {
      when(() => context.request).thenReturn(
        Request.post(
          Uri.parse('http://localhost/orders/CKB-90214/review'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'rating': 5,
            'comment': 'Sayurannya masih sangat segar!',
          }),
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '4', 'status': 'dikirim'},
        ]),
      );

      final response = await route.onRequest(context, 'CKB-90214');
      expect(response.statusCode, HttpStatus.unprocessableEntity);

      final body = jsonDecode(await response.body()) as Map<String, dynamic>;
      final error = body['error'] as Map<String, dynamic>;
      expect(error['code'], 'VALIDATION_ERROR');
      expect(
        error['message'],
        'Ulasan hanya bisa diberikan setelah pesanan selesai.',
      );
    });

    test('POST pada pesanan yang sudah punya ulasan membalas 409 CONFLICT',
        () async {
      when(() => context.request).thenReturn(
        Request.post(
          Uri.parse('http://localhost/orders/CKB-89753/review'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'rating': 5,
            'comment': 'Sayurannya masih sangat segar!',
          }),
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '4', 'status': 'selesai'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('SELECT id FROM cookbox_app.reviews')),
          any(),
        ),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '1'},
        ]),
      );

      final response = await route.onRequest(context, 'CKB-89753');
      expect(response.statusCode, HttpStatus.conflict);
    });

    test('POST JSON valid membuat ulasan tanpa foto dan membalas 201',
        () async {
      when(() => context.request).thenReturn(
        Request.post(
          Uri.parse('http://localhost/orders/CKB-89945/review'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'rating': 5,
            'comment': '  Sayurannya segar dan pengiriman cepat!  ',
          }),
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '3', 'status': 'selesai'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('SELECT id FROM cookbox_app.reviews')),
          any(),
        ),
      ).thenAnswer((_) async => _rowsResult(const []));
      when(
        () => db.execute(
          any(that: contains('INSERT INTO cookbox_app.reviews')),
          any(),
        ),
      ).thenAnswer((_) async => _mutationResult(lastInsertId: 12));
      when(
        () => db.execute(
          any(
            that: contains(
              'SELECT id, rating, comment, photo_url, created_at',
            ),
          ),
          any(),
        ),
      ).thenAnswer(
        (_) async => _rowsResult([
          {
            'id': '12',
            'rating': '5',
            'comment': 'Sayurannya segar dan pengiriman cepat!',
            'photo_url': null,
            'created_at': '2026-12-12 10:00:00',
          },
        ]),
      );

      final response = await route.onRequest(context, 'CKB-89945');
      expect(response.statusCode, HttpStatus.created);

      final body = jsonDecode(await response.body()) as Map<String, dynamic>;
      expect(body['id'], '12');
      expect(body['rating'], 5);
      expect(body['comment'], 'Sayurannya segar dan pengiriman cepat!');
      expect(body.containsKey('photoUrl'), isTrue);
      expect(body['photoUrl'], isNull);
      expect(body['createdAt'], isA<String>());
    });

    test('POST multipart dengan foto PNG menyimpan file dan mengembalikan URL',
        () async {
      const boundary = '----CookBoxTestBoundary12345';
      final bodyBytes = _buildMultipartBody(
        boundary: boundary,
        fields: {
          'rating': '5',
          'comment': 'Foto paket bahan masaknya rapi banget!',
        },
        fileFieldName: 'photo',
        fileName: 'hasil.png',
        fileContentType: 'image/png',
        fileBytes: validPngBytes,
      );

      when(() => context.request).thenReturn(
        Request.post(
          Uri.parse('http://localhost/orders/CKB-89945/review'),
          headers: {
            'content-type': 'multipart/form-data; boundary=$boundary',
          },
          body: bodyBytes,
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '3', 'status': 'selesai'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('SELECT id FROM cookbox_app.reviews')),
          any(),
        ),
      ).thenAnswer((_) async => _rowsResult(const []));

      String? capturedPhotoUrl;
      when(
        () => db.execute(
          any(that: contains('INSERT INTO cookbox_app.reviews')),
          any(),
        ),
      ).thenAnswer((inv) async {
        final params = inv.positionalArguments[1] as Map<String, dynamic>;
        capturedPhotoUrl = params['photoUrl'] as String?;
        return _mutationResult(lastInsertId: 13);
      });
      when(
        () => db.execute(
          any(
            that: contains(
              'SELECT id, rating, comment, photo_url, created_at',
            ),
          ),
          any(),
        ),
      ).thenAnswer(
        (_) async => _rowsResult([
          {
            'id': '13',
            'rating': '5',
            'comment': 'Foto paket bahan masaknya rapi banget!',
            'photo_url': capturedPhotoUrl,
            'created_at': '2026-12-12 10:05:00',
          },
        ]),
      );

      addTearDown(() async => deleteLocalReviewPhoto(capturedPhotoUrl));

      final response = await route.onRequest(context, 'CKB-89945');
      expect(response.statusCode, HttpStatus.created);
      expect(capturedPhotoUrl, startsWith('/uploads/reviews/review_3_'));
      expect(capturedPhotoUrl, endsWith('.png'));

      final fileOnDisk = resolveLocalReviewPhotoFile(capturedPhotoUrl);
      expect(fileOnDisk, isNotNull);
      expect(fileOnDisk!.existsSync(), isTrue);

      final body = jsonDecode(await response.body()) as Map<String, dynamic>;
      expect(body['photoUrl'], capturedPhotoUrl);
    });

    test('PUT tanpa ulasan yang ada membalas 404 NOT_FOUND', () async {
      when(() => context.request).thenReturn(
        Request.put(
          Uri.parse('http://localhost/orders/CKB-89945/review'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'rating': 4,
            'comment': 'Mau ubah ulasan yang belum ada.',
          }),
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '3', 'status': 'selesai'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('SELECT id, photo_url')),
          any(),
        ),
      ).thenAnswer((_) async => _rowsResult(const []));

      final response = await route.onRequest(context, 'CKB-89945');
      expect(response.statusCode, HttpStatus.notFound);
    });

    test('PUT dengan removePhoto=true menghapus photoUrl menjadi null (200)',
        () async {
      when(() => context.request).thenReturn(
        Request.put(
          Uri.parse('http://localhost/orders/CKB-89753/review'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'rating': 4,
            'comment': 'Ulasan diperbarui tanpa foto lagi.',
            'removePhoto': true,
          }),
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '4', 'status': 'selesai'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('SELECT id, photo_url')),
          any(),
        ),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '1', 'photo_url': '/uploads/reviews/tidak_ada.jpg'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('UPDATE cookbox_app.reviews')),
          any(),
        ),
      ).thenAnswer((_) async => _mutationResult());
      when(
        () => db.execute(
          any(
            that: contains(
              'SELECT id, rating, comment, photo_url, created_at',
            ),
          ),
          any(),
        ),
      ).thenAnswer(
        (_) async => _rowsResult([
          {
            'id': '1',
            'rating': '4',
            'comment': 'Ulasan diperbarui tanpa foto lagi.',
            'photo_url': null,
            'created_at': '2026-12-12 09:00:00',
          },
        ]),
      );

      final response = await route.onRequest(context, 'CKB-89753');
      expect(response.statusCode, HttpStatus.ok);

      final body = jsonDecode(await response.body()) as Map<String, dynamic>;
      expect(body['rating'], 4);
      expect(body['photoUrl'], isNull);

      verify(
        () => db.execute(
          any(that: contains('UPDATE cookbox_app.reviews')),
          any(
            that: predicate<Map<String, dynamic>>(
              (p) => p['photoUrl'] == null && p['rating'] == 4,
            ),
          ),
        ),
      ).called(1);
    });

    test('DELETE ulasan yang ada membalas 204 No Content', () async {
      when(() => context.request).thenReturn(
        Request.delete(
          Uri.parse('http://localhost/orders/CKB-89753/review'),
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '4'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('SELECT id, photo_url')),
          any(),
        ),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '1', 'photo_url': null},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('DELETE FROM cookbox_app.reviews')),
          any(),
        ),
      ).thenAnswer((_) async => _mutationResult());

      final response = await route.onRequest(context, 'CKB-89753');
      expect(response.statusCode, HttpStatus.noContent);
    });

    test('DELETE tanpa ulasan membalas 404 NOT_FOUND', () async {
      when(() => context.request).thenReturn(
        Request.delete(
          Uri.parse('http://localhost/orders/CKB-89945/review'),
        ),
      );
      when(
        () => db.execute(any(that: contains('FROM cookbox_app.orders')), any()),
      ).thenAnswer(
        (_) async => _rowsResult([
          {'id': '3'},
        ]),
      );
      when(
        () => db.execute(
          any(that: contains('SELECT id, photo_url')),
          any(),
        ),
      ).thenAnswer((_) async => _rowsResult(const []));

      final response = await route.onRequest(context, 'CKB-89945');
      expect(response.statusCode, HttpStatus.notFound);
    });
  });
}
