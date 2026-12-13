import 'dart:convert';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/cart_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// POST /cart/items.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return methodNotAllowedResponse();
  }

  try {
    final userId = _userId(context);
    if (userId == null)
      return unauthorized('Token tidak valid atau kedaluwarsa.');

    final body = await _readJsonObject(context);
    if (body == null)
      return badRequest('Body permintaan harus berupa objek JSON.');

    String? validationMessage;
    final input = parseCartItemInput(
      body,
      onError: (message) => validationMessage = message,
    );
    if (input == null) return validationError(validationMessage!);

    final menu = await PlatformClient().getMenu(input.menuId);
    if (menu == null) return notFound('Menu tidak ditemukan.');

    final umkmId = int.tryParse(menu['umkmId']?.toString() ?? '');
    final title = menu['title']?.toString().trim();
    final merchantName = menu['merchantName']?.toString().trim();
    final unitPrice = int.tryParse(menu['price']?.toString() ?? '');
    final stock = int.tryParse(menu['stock']?.toString() ?? '');
    if (umkmId == null ||
        umkmId <= 0 ||
        title == null ||
        title.isEmpty ||
        merchantName == null ||
        merchantName.isEmpty ||
        unitPrice == null ||
        unitPrice < 0 ||
        stock == null ||
        stock < 0) {
      return serverErrorResponse();
    }

    final db = context.read<Database>();
    final existing = await db.execute(
      'SELECT quantity FROM cookbox_app.cart_items '
      'WHERE user_id = :userId AND menu_id = :menuId LIMIT 1',
      {'userId': userId, 'menuId': input.menuId},
    );
    final currentQuantity = existing.rows.isEmpty
        ? 0
        : int.tryParse(existing.rows.first.colByName('quantity') ?? '') ?? 0;
    if (currentQuantity + input.quantity > stock) {
      return conflict('Stok menu tidak mencukupi.');
    }

    await db.execute(
      'INSERT INTO cookbox_app.cart_items '
      '(user_id, menu_id, umkm_id, menu_title, subtitle, merchant_name, '
      'image_url, unit_price, quantity) '
      'VALUES (:userId, :menuId, :umkmId, :menuTitle, :subtitle, '
      ':merchantName, :imageUrl, :unitPrice, :quantity) '
      'ON DUPLICATE KEY UPDATE '
      'quantity = quantity + VALUES(quantity), '
      'umkm_id = VALUES(umkm_id), '
      'menu_title = VALUES(menu_title), '
      'subtitle = VALUES(subtitle), '
      'merchant_name = VALUES(merchant_name), '
      'image_url = VALUES(image_url), '
      'unit_price = VALUES(unit_price)',
      {
        'userId': userId,
        'menuId': input.menuId,
        'umkmId': umkmId,
        'menuTitle': title,
        'subtitle': menu['subtitle']?.toString(),
        'merchantName': merchantName,
        'imageUrl': menu['imageUrl']?.toString(),
        'unitPrice': unitPrice,
        'quantity': input.quantity,
      },
    );
    return await _cartItemResponse(db, userId, input.menuId, menu);
  } on PlatformUnavailableException {
    return serviceUnavailableResponse();
  } catch (e, st) {
    print('[POST /cart/items] Error: $e');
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
