import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/menu_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /menus?q=&category= — Daftar menu aktif dengan pencarian dan filter kategori.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  try {
    final db = context.read<Database>();
    final queryParams = context.request.uri.queryParameters;
    final q = (queryParams['q'] ?? '').trim();
    final category = (queryParams['category'] ?? '').trim();

    final conditions = <String>['m.is_active = 1'];
    final params = <String, dynamic>{};

    // Cari tanpa membedakan huruf besar/kecil di judul dan subtitle menu.
    if (q.isNotEmpty) {
      conditions.add(
        '(LOWER(m.title) LIKE LOWER(:q) OR LOWER(m.subtitle) LIKE LOWER(:q))',
      );
      params['q'] = '%$q%';
    }

    if (category.isNotEmpty) {
      conditions.add('c.name = :category');
      params['category'] = category;
    }

    final sql = '$baseMenuSelectSql'
        'WHERE ${conditions.join(' AND ')} '
        'ORDER BY m.id ASC';

    final result = await db.execute(sql, params);
    final menus = await hydrateMenus(db, result.rows);

    return Response.json(body: menus);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /menus] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
