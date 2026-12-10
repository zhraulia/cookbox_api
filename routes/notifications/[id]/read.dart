import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/notification_queries.dart';
import 'package:dart_frog/dart_frog.dart';

/// PATCH /notifications/{id}/read — Menandai satu notifikasi sudah dibaca.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.patch) {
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

    // Update idempoten; jika id tidak ada atau milik orang lain, fetch bernilai null.
    await db.execute(
      'UPDATE cookbox_app.notifications '
      'SET is_read = 1 '
      'WHERE id = :id AND user_id = :userId',
      {'id': notifId, 'userId': userId},
    );

    final notification = await fetchNotificationByIdForUser(
      db,
      id: notifId,
      userId: userId,
    );
    if (notification == null) {
      return notFound('Notifikasi tidak ditemukan.');
    }

    return Response.json(body: notification);
  } catch (e, st) {
    // ignore: avoid_print
    print('[PATCH /notifications/$id/read] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
