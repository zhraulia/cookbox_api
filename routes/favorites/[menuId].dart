import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/favorite_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// Route `/favorites/{menuId}` — menangani `PUT` (tambah) dan `DELETE` (hapus).
Future<Response> onRequest(RequestContext context, String menuId) async {
  final method = context.request.method;
  if (method == HttpMethod.put) {
    return _handleAddFavorite(context, menuId);
  }
  if (method == HttpMethod.delete) {
    return _handleRemoveFavorite(context, menuId);
  }
  return methodNotAllowedResponse();
}

/// PUT /favorites/{menuId} — Menambahkan menu ke favorit secara idempoten.
Future<Response> _handleAddFavorite(
  RequestContext context,
  String rawMenuId,
) async {
  final parsedMenuId = parsePositiveIntId(rawMenuId);
  if (parsedMenuId == null) {
    return notFound('Menu tidak ditemukan.');
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final platformClient = PlatformClient();
    final Map<String, dynamic>? menuJson;
    final dynamic categoriesJson;
    try {
      menuJson = await platformClient.getMenu(parsedMenuId);
      if (menuJson == null) {
        return notFound('Menu tidak ditemukan.');
      }
      categoriesJson = await platformClient.getJson('/categories');
    } on PlatformUnavailableException {
      return serviceUnavailableResponse();
    }

    final categoryName = menuJson['category']?.toString() ?? '';
    final categoryId = findCategoryIdByName(categoriesJson, categoryName);
    if (categoryId == null) {
      // ignore: avoid_print
      print(
        '[PUT /favorites/$rawMenuId] Kategori "$categoryName" '
        'tidak ditemukan pada /categories.',
      );
      return serverErrorResponse();
    }

    final db = context.read<Database>();
    await db.execute(
      'INSERT INTO cookbox_app.favorites (user_id, menu_id, category_id) '
      'VALUES (:userId, :menuId, :categoryId) '
      'ON DUPLICATE KEY UPDATE category_id = VALUES(category_id)',
      {
        'userId': userId,
        'menuId': parsedMenuId,
        'categoryId': categoryId,
      },
    );

    return Response(statusCode: HttpStatus.noContent);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[PUT /favorites/$rawMenuId] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

/// DELETE /favorites/{menuId} — Menghapus menu dari favorit secara idempoten.
Future<Response> _handleRemoveFavorite(
  RequestContext context,
  String rawMenuId,
) async {
  final parsedMenuId = parsePositiveIntId(rawMenuId);
  if (parsedMenuId == null) {
    return notFound('Menu tidak ditemukan.');
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    await db.execute(
      'DELETE FROM cookbox_app.favorites '
      'WHERE user_id = :userId AND menu_id = :menuId',
      {
        'userId': userId,
        'menuId': parsedMenuId,
      },
    );

    return Response(statusCode: HttpStatus.noContent);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[DELETE /favorites/$rawMenuId] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
