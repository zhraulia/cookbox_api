import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/mappers.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /umkms/{id} — Detail satu UMKM berdasarkan ID.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  final umkmId = parsePositiveIntId(id);
  if (umkmId == null) {
    return notFoundResponse('UMKM tidak ditemukan.');
  }

  try {
    final db = context.read<Database>();
    const sql = '''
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
WHERE u.id = :id
LIMIT 1
''';

    final result = await db.execute(sql, {'id': umkmId});
    if (result.rows.isEmpty) {
      return notFoundResponse('UMKM tidak ditemukan.');
    }

    return Response.json(body: umkmRowToJson(result.rows.first));
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /umkms/$id] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
