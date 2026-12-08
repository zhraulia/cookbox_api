import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/mappers.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /umkm-updates?umkmId= — Daftar kabar promo UMKM, urut terbaru dulu.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  try {
    final db = context.read<Database>();
    final rawUmkmId =
        (context.request.uri.queryParameters['umkmId'] ?? '').trim();

    final params = <String, dynamic>{};
    var whereClause = '';

    if (rawUmkmId.isNotEmpty) {
      final parsedUmkmId = parsePositiveIntId(rawUmkmId);
      if (parsedUmkmId == null) {
        return Response.json(body: <Map<String, dynamic>>[]);
      }
      whereClause = 'WHERE umkm_id = :umkmId ';
      params['umkmId'] = parsedUmkmId;
    }

    final sql = '''
SELECT
  id,
  umkm_id,
  promo_type,
  discount_percent,
  title,
  body,
  created_at
FROM umkm_updates
$whereClause
ORDER BY created_at DESC, id DESC
''';

    final result = await db.execute(sql, params);
    final updates = result.rows.map(umkmUpdateRowToJson).toList();

    return Response.json(body: updates);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /umkm-updates] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
