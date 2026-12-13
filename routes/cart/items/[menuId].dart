import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/cart_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// PUT /cart/items/{menuId} dan DELETE /cart/items/{menuId}.
Future<Response> onRequest(RequestContext context, String menuId) async {
  final parsedMenuId = parsePositiveIntId(menuId);
  if (parsedMenuId == null) return notFound('Menu tidak ditemukan.');

  switch (context.request.method) {
    case HttpMethod.put:
      return _updateQuantity(context, parsedMenuId);
    case HttpMethod.delete:
      return _deleteItem(context, parsedMenuId);
    default:
      return methodNotAllowedResponse();
  }
}

Future<Response> _updateQuantity(RequestContext context, int menuId) async {
  try {
    final userId = _userId(context);
    if (userId == null)
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    final body = await _readJsonObject(context);
    if (body == null)
      return badRequest('Body permintaan harus berupa objek JSON.');

    String? validationMessage;
    final input = parseCartItemInput(
      {...body, 'menuId': menuId},
      onError: (message) => validationMessage = message,
    );
    if (input == null) return validationError(validationMessage!);

    final menu = await PlatformClient().getMenu(menuId);
    if (menu == null) return notFound('Menu tidak ditemukan.');
    final stock = int.tryParse(menu['stock']?.toString() ?? '');
    if (stock == null || stock < 0) return serverErrorResponse();
    if (input.quantity > stock) {
      return conflict('Stok menu tidak mencukupi.');
    }

    final db = context.read<Database>();
    final update = await db.execute(
      'UPDATE cookbox_app.cart_items '
      'SET quantity = :quantity '
      'WHERE user_id = :userId AND menu_id = :menuId',
      {'quantity': input.quantity, 'userId': userId, 'menuId': menuId},
    );
    if (update.affectedRows.toInt() == 0) {
      return notFound('Item keranjang tidak ditemukan.');
    }

    return await _cartItemResponse(db, userId, menuId, menu);
  } on PlatformUnavailableException {
    return serviceUnavailableResponse();
  } catch (e, st) {
    print('[PUT /cart/items] Error: $e');
    print(st);
    return serverErrorResponse();
  }
}

Future<Response> _deleteItem(RequestContext context, int menuId) async {
  try {
    final userId = _userId(context);
    if (userId == null)
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    await context.read<Database>().execute(
      'DELETE FROM cookbox_app.cart_items '
      'WHERE user_id = :userId AND menu_id = :menuId',
      {'userId': userId, 'menuId': menuId},
    );
    return Response(statusCode: HttpStatus.noContent);
  } catch (e, st) {
    print('[DELETE /cart/items] Error: $e');
    print(st);
    return serverErrorResponse();
  }
}

int? _userId(RequestContext context) {
  final authUser = context.read<AuthUser>();
  return int.tryParse(authUser.userId);
}

Future<Map<String, dynamic>?> _readJsonObject(RequestContext context) async {
  try {
    final decoded = jsonDecode(await context.request.body());
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

Future<Response> _cartItemResponse(
  Database db,
  int userId,
  int menuId,
  Map<String, dynamic> menu,
) async {
  final result = await db.execute(
    'SELECT quantity FROM cookbox_app.cart_items '
    'WHERE user_id = :userId AND menu_id = :menuId',
    {'userId': userId, 'menuId': menuId},
  );
  if (result.rows.isEmpty) return notFound('Item keranjang tidak ditemukan.');
  final quantity = int.tryParse(result.rows.first.colByName('quantity') ?? '');
  if (quantity == null) return serverErrorResponse();
  return Response.json(
    body: {...menu, 'menuId': menuId.toString(), 'quantity': quantity},
  );
}
