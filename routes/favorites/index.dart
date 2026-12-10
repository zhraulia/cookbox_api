import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /favorites — Daftar menu favorit pengguna yang login, terbaru dulu.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    final result = await db.execute(
      'SELECT menu_id '
      'FROM cookbox_app.favorites '
      'WHERE user_id = :userId '
      'ORDER BY created_at DESC, id DESC',
      {'userId': userId},
    );

    if (result.rows.isEmpty) {
      return Response.json(body: <Map<String, dynamic>>[]);
    }

    final menuIds = <int>[];
    for (final row in result.rows) {
      final parsedId = int.tryParse(row.colByName('menu_id') ?? '');
      if (parsedId != null && parsedId > 0) {
        menuIds.add(parsedId);
      }
    }

    if (menuIds.isEmpty) {
      return Response.json(body: <Map<String, dynamic>>[]);
    }

    final platformClient = PlatformClient();
    final List<Map<String, dynamic>?> fetchedMenus;
    try {
      fetchedMenus = await Future.wait(
        menuIds.map(platformClient.getMenu),
      );
    } on PlatformUnavailableException {
      return serviceUnavailableResponse();
    }

    final menus = fetchedMenus.whereType<Map<String, dynamic>>().toList();
    return Response.json(body: menus);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[GET /favorites] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
