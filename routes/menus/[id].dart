import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/menu_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /menus/{id} — Detail satu menu aktif berdasarkan ID.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  final menuId = parsePositiveIntId(id);
  if (menuId == null) {
    return notFoundResponse('Menu tidak ditemukan.');
  }

  try {
    final db = context.read<Database>();
    final sql = '$baseMenuSelectSql'
        'WHERE m.id = :id AND m.is_active = 1 '
        'LIMIT 1';

    final result = await db.execute(sql, {'id': menuId});
    if (result.rows.isEmpty) {
      return notFoundResponse('Menu tidak ditemukan.');
    }

    final menus = await hydrateMenus(db, result.rows);
    return Response.json(body: menus.first);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /menus/$id] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
