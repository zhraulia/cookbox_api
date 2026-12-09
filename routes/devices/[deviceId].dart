import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:dart_frog/dart_frog.dart';

/// DELETE /devices/{deviceId} — Menghapus perangkat FCM milik pengguna login.
Future<Response> onRequest(RequestContext context, String deviceId) async {
  if (context.request.method != HttpMethod.delete) {
    return methodNotAllowedResponse();
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();

    // Hanya hapus jika device_id milik user yang sedang login (idempoten).
    await db.execute(
      'DELETE FROM cookbox_app.devices '
      'WHERE device_id = :deviceId AND user_id = :userId',
      {
        'deviceId': deviceId,
        'userId': userId,
      },
    );

    return Response(statusCode: HttpStatus.noContent);
  } catch (e, st) {
    // ignore: avoid_print
    print('[DELETE /devices/$deviceId] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
