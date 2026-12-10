import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:dart_frog/dart_frog.dart';

/// DELETE /notifications/{id} — Menghapus permanen satu notifikasi milik user.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.delete) {
    return methodNotAllowedResponse();
  }

  final notifId = parsePositiveIntId(id);
  if (notifId == null) {
    return notFound('Notifikasi tidak ditemukan.');
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    final result = await db.execute(
      'DELETE FROM cookbox_app.notifications '
      'WHERE id = :id AND user_id = :userId',
      {'id': notifId, 'userId': userId},
    );

    if (result.affectedRows.toInt() == 0) {
      return notFound('Notifikasi tidak ditemukan.');
    }

    return Response(statusCode: HttpStatus.noContent);
  } catch (e, st) {
    // ignore: avoid_print
    print('[DELETE /notifications/$id] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
