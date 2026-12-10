import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/order_queries.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /orders/{id} — Mengambil detail pesanan berdasarkan `order_code`.
Future<Response> onRequest(RequestContext context, String id) async {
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
    final order = await fetchOrderByCodeForUser(
      db,
      orderCode: id,
      userId: userId,
    );

    if (order == null) {
      return notFound('Pesanan tidak ditemukan.');
    }

    return Response.json(body: order);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /orders/$id] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
