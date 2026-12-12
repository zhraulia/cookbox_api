import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/cart_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// Menangani `GET /cart` dan `DELETE /cart` untuk pengguna login.
Future<Response> onRequest(RequestContext context) async {
  switch (context.request.method) {
    case HttpMethod.get:
      return _handleGetCart(context);
    case HttpMethod.delete:
      return _handleClearCart(context);
    default:
      return methodNotAllowedResponse();
  }
}

Future<Response> _handleGetCart(RequestContext context) async {
  try {
    final userId = _authenticatedUserId(context);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final result = await context.read<Database>().execute(
      'SELECT menu_id, umkm_id, menu_title, subtitle, merchant_name, '
      'image_url, unit_price, quantity '
      'FROM cookbox_app.cart_items '
      'WHERE user_id = :userId '
      'ORDER BY updated_at DESC, id DESC',
      {'userId': userId},
    );

    final items = result.rows
        .map((row) => cartItemMapToJson(row.assoc()))
        .toList();
    return Response.json(body: items);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[GET /cart] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

Future<Response> _handleClearCart(RequestContext context) async {
  try {
    final userId = _authenticatedUserId(context);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    await context.read<Database>().execute(
      'DELETE FROM cookbox_app.cart_items WHERE user_id = :userId',
      {'userId': userId},
    );
    return Response(statusCode: HttpStatus.noContent);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[DELETE /cart] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

int? _authenticatedUserId(RequestContext context) {
  final authUser = context.read<AuthUser>();
  return int.tryParse(authUser.userId);
}
