import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/cart_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// Mengubah atau menghapus satu item milik pengguna login.
Future<Response> onRequest(RequestContext context, String menuId) async {
  switch (context.request.method) {
    case HttpMethod.put:
      return _handleUpdateCartItem(context, menuId);
    case HttpMethod.delete:
      return _handleDeleteCartItem(context, menuId);
    default:
      return methodNotAllowedResponse();
  }
}

Future<Response> _handleUpdateCartItem(
  RequestContext context,
  String rawMenuId,
) async {
  final parsedMenuId = _parseMenuId(rawMenuId);
  if (parsedMenuId == null) {
    return notFound('Item keranjang tidak ditemukan.');
  }

  try {
    final userId = _authenticatedUserId(context);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(await context.request.body());
    } on Object {
      return badRequest('Body permintaan harus berupa JSON yang valid.');
    }
    if (decoded is! Map<String, dynamic>) {
      return badRequest('Body permintaan harus berupa objek JSON.');
    }

    final validation = validateUpdateCartItemBody(decoded);
    if (!validation.isValid) {
      return validationError(validation.errorMessage!);
    }
    final quantity = validation.data!.quantity;

    final db = context.read<Database>();
    await db.execute(
      'UPDATE cookbox_app.cart_items '
      'SET quantity = :quantity '
      'WHERE user_id = :userId AND menu_id = :menuId',
      {
        'quantity': quantity,
        'userId': userId,
        'menuId': parsedMenuId,
      },
    );

    final result = await db.execute(
      'SELECT menu_id, umkm_id, menu_title, subtitle, merchant_name, '
      'image_url, unit_price, quantity '
      'FROM cookbox_app.cart_items '
      'WHERE user_id = :userId AND menu_id = :menuId '
      'LIMIT 1',
      {'userId': userId, 'menuId': parsedMenuId},
    );
    if (result.rows.isEmpty) {
      return notFound('Item keranjang tidak ditemukan.');
    }

    return Response.json(body: cartItemMapToJson(result.rows.first.assoc()));
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[PUT /cart/items/$rawMenuId] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

Future<Response> _handleDeleteCartItem(
  RequestContext context,
  String rawMenuId,
) async {
  final parsedMenuId = _parseMenuId(rawMenuId);
  if (parsedMenuId == null) {
    return notFound('Item keranjang tidak ditemukan.');
  }

  try {
    final userId = _authenticatedUserId(context);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    await context.read<Database>().execute(
      'DELETE FROM cookbox_app.cart_items '
      'WHERE user_id = :userId AND menu_id = :menuId',
      {'userId': userId, 'menuId': parsedMenuId},
    );
    return Response(statusCode: HttpStatus.noContent);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[DELETE /cart/items/$rawMenuId] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

int? _parseMenuId(String rawMenuId) {
  if (!RegExp(r'^[1-9]\d*$').hasMatch(rawMenuId)) return null;
  return int.tryParse(rawMenuId);
}

int? _authenticatedUserId(RequestContext context) {
  final authUser = context.read<AuthUser>();
  return int.tryParse(authUser.userId);
}
