import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:dart_frog/dart_frog.dart';

/// POST /notifications/read-all — Menandai semua notifikasi user sudah dibaca.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return methodNotAllowedResponse();
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    await db.execute(
      'UPDATE cookbox_app.notifications '
      'SET is_read = 1 '
      'WHERE user_id = :userId AND is_read = 0',
      {'userId': userId},
    );

    return Response(statusCode: HttpStatus.noContent);
  } catch (e, st) {
    // ignore: avoid_print
    print('[POST /notifications/read-all] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
