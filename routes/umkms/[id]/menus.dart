import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/menu_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /umkms/{id}/menus — Daftar menu aktif milik satu UMKM.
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

    // Pastikan UMKM ada agar ID UMKM yang tidak terdaftar membalas 404.
    final umkmCheck = await db.execute(
      'SELECT id FROM umkms WHERE id = :id LIMIT 1',
      {'id': umkmId},
    );
    if (umkmCheck.rows.isEmpty) {
      return notFoundResponse('UMKM tidak ditemukan.');
    }

    final sql = '$baseMenuSelectSql'
        'WHERE m.umkm_id = :umkmId AND m.is_active = 1 '
        'ORDER BY m.id ASC';

    final result = await db.execute(sql, {'umkmId': umkmId});
    final menus = await hydrateMenus(db, result.rows);

    return Response.json(body: menus);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /umkms/$id/menus] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
