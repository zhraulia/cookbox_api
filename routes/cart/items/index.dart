import 'dart:convert';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/cart_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// Menambahkan item ke keranjang pengguna login.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return methodNotAllowedResponse();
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

    final validation = validateAddCartItemBody(decoded);
    if (!validation.isValid) {
      return validationError(validation.errorMessage!);
    }
    final input = validation.data!;

    final Map<String, dynamic>? menu;
    try {
      menu = await PlatformClient().getMenu(input.menuId);
    } on PlatformUnavailableException {
      return serviceUnavailableResponse();
    }
    if (menu == null) {
      return notFound('Menu tidak ditemukan atau tidak aktif.');
    }

    final rawPrice = menu['price'];
    if (rawPrice == null) {
      return validationError('Menu yang dipilih belum memiliki harga.');
    }
    if (rawPrice is! num) {
      return serverErrorResponse();
    }

    final umkmId = int.tryParse(menu['umkmId']?.toString() ?? '');
    if (umkmId == null || umkmId <= 0) {
      return serverErrorResponse();
    }

    final db = context.read<Database>();
    await db.execute(
      'INSERT INTO cookbox_app.cart_items '
      '(user_id, menu_id, umkm_id, menu_title, subtitle, merchant_name, '
      'image_url, unit_price, quantity) '
      'VALUES (:userId, :menuId, :umkmId, :menuTitle, :subtitle, '
      ':merchantName, :imageUrl, :unitPrice, :quantity) '
      'ON DUPLICATE KEY UPDATE '
      'umkm_id = VALUES(umkm_id), '
      'menu_title = VALUES(menu_title), '
      'subtitle = VALUES(subtitle), '
      'merchant_name = VALUES(merchant_name), '
      'image_url = VALUES(image_url), '
      'unit_price = VALUES(unit_price), '
      'quantity = quantity + VALUES(quantity), '
      'updated_at = CURRENT_TIMESTAMP',
      {
        'userId': userId,
        'menuId': input.menuId,
        'umkmId': umkmId,
        'menuTitle': menu['title']?.toString() ?? '',
        'subtitle': menu['subtitle']?.toString(),
        'merchantName': menu['merchantName']?.toString() ?? '',
        'imageUrl': menu['imageUrl']?.toString(),
        'unitPrice': rawPrice.toInt(),
        'quantity': input.quantity,
      },
    );

    final result = await db.execute(
      'SELECT menu_id, umkm_id, menu_title, subtitle, merchant_name, '
      'image_url, unit_price, quantity '
      'FROM cookbox_app.cart_items '
      'WHERE user_id = :userId AND menu_id = :menuId '
      'LIMIT 1',
      {'userId': userId, 'menuId': input.menuId},
    );
    if (result.rows.isEmpty) {
      return serverErrorResponse();
    }

    return Response.json(body: cartItemMapToJson(result.rows.first.assoc()));
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[POST /cart/items] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

int? _authenticatedUserId(RequestContext context) {
  final authUser = context.read<AuthUser>();
  return int.tryParse(authUser.userId);
}
