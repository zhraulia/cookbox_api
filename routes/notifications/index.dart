import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/notification_queries.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /notifications?unread=&type=&after= — Riwayat notifikasi user login.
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

    final queryParams = context.request.uri.queryParameters;
    final rawUnread = (queryParams['unread'] ?? '').trim();
    final rawType = (queryParams['type'] ?? '').trim();
    final rawAfter = (queryParams['after'] ?? '').trim();

    final conditions = <String>['user_id = :userId'];
    final params = <String, dynamic>{'userId': userId};

    if (rawUnread == 'true') {
      conditions.add('is_read = 0');
    }

    if (rawType.isNotEmpty) {
      if (!isValidNotificationType(rawType)) {
        return validationError('Tipe notifikasi tidak valid.');
      }
      conditions.add('type = :type');
      params['type'] = rawType;
    }

    if (rawAfter.isNotEmpty) {
      final afterId = parseNonNegativeAfter(rawAfter);
      if (afterId == null) {
        return validationError(
          'Parameter after harus berupa bilangan bulat >= 0.',
        );
      }
      conditions.add('id > :after');
      params['after'] = afterId;
    }

    final db = context.read<Database>();

    // unreadCount selalu menghitung semua notifikasi belum dibaca milik user,
    // tidak terpengaruh filter unread/type/after.
    final countResult = await db.execute(
      'SELECT COUNT(*) AS unread_count '
      'FROM cookbox_app.notifications '
      'WHERE user_id = :userId AND is_read = 0',
      {'userId': userId},
    );
    final unreadCount = int.tryParse(
          countResult.rows.first.colByName('unread_count') ?? '',
        ) ??
        0;

    final listResult = await db.execute(
      'SELECT id, user_id, type, title, body, related_id, is_read, created_at '
      'FROM cookbox_app.notifications '
      'WHERE ${conditions.join(' AND ')} '
      'ORDER BY id DESC '
      'LIMIT 100',
      params,
    );

    final items = await hydrateNotifications(
      db,
      listResult.rows,
      userId: userId,
    );

    return Response.json(
      body: {
        'unreadCount': unreadCount,
        'items': items,
      },
    );
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /notifications] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
