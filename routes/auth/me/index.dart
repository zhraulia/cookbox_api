import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /auth/me — Mengambil profil pengguna yang sedang login dari [AuthUser].
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  try {
    final authUser = context.read<AuthUser>();
    final db = context.read<Database>();

    final result = await db.execute(
      'SELECT id, name, phone_number '
      'FROM cookbox_app.users WHERE id = :id LIMIT 1',
      {'id': authUser.userId},
    );

    if (result.rows.isEmpty) {
      return unauthorized('Pengguna tidak ditemukan.');
    }

    final row = result.rows.first;
    return Response.json(
      body: {
        'id': row.colByName('id') ?? '',
        'name': row.colByName('name') ?? '',
        'phoneNumber': row.colByName('phone_number') ?? '',
      },
    );
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[GET /auth/me] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
