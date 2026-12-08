import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/mappers.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /umkms?q=&category= — Daftar UMKM dengan pencarian dan filter kategori.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  try {
    final db = context.read<Database>();
    final queryParams = context.request.uri.queryParameters;
    final q = (queryParams['q'] ?? '').trim();
    final category = (queryParams['category'] ?? '').trim();

    final conditions = <String>[];
    final params = <String, dynamic>{};

    // Cari tanpa membedakan huruf besar/kecil di nama dan deskripsi UMKM.
    if (q.isNotEmpty) {
      conditions.add(
        '(LOWER(u.name) LIKE LOWER(:q) OR LOWER(u.description) LIKE LOWER(:q))',
      );
      params['q'] = '%$q%';
    }

    if (category.isNotEmpty) {
      conditions.add('c.name = :category');
      params['category'] = category;
    }

    final whereClause =
        conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')} ';

    final sql = '''
SELECT
  u.id,
  u.name,
  u.description,
  c.name AS category,
  u.rating,
  u.address,
  u.phone_number,
  u.image_url,
  u.latitude,
  u.longitude
FROM umkms u
INNER JOIN categories c ON u.category_id = c.id
$whereClause
ORDER BY u.id ASC
''';

    final result = await db.execute(sql, params);
    final umkms = result.rows.map(umkmRowToJson).toList();

    return Response.json(body: umkms);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /umkms] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
