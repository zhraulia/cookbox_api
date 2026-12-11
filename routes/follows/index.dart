import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/follow_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /follows — Daftar UMKM yang diikuti pengguna login, terbaru dulu.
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
      'SELECT umkm_id, promo_types, min_discount '
      'FROM cookbox_app.follows '
      'WHERE user_id = :userId '
      'ORDER BY created_at DESC, id DESC',
      {'userId': userId},
    );

    final follows = result.rows
        .map((row) => followMapToJson(row.assoc()))
        .toList();

    return Response.json(body: follows);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[GET /follows] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
